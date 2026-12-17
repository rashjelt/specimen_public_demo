// Step 1a's plain numbers per tab (Train's own screens in TrainReadouts.swift), read from the local database only.
// Each is a GRDB observation: the
// screen updates by itself after a download.
import Foundation
import GRDB
import HealthCore

public struct FoodTotals: Sendable, Equatable {
  public var entries = 0
  public var kcal = 0.0
  public var protein = 0.0
  public var carbs = 0.0
  public var fat = 0.0
}

public struct FoodNumbers: Sendable, Equatable {
  public let day: String
  public let food: FoodTotals
  public let foods: Int
  public let meals: Int
}

public struct SubstanceNumbers: Sendable, Equatable {
  public let day: String
  public let caffeine: Int
  public let nicotine: Int
  public let supplements: Int
  public let lastLog: Date?
  public let lastNightOut: String?
}

/// Body (step 2): the trend from every weigh-in, the latest one and the
/// recent list.
public struct BodyNumbers: Sendable, Equatable {
  /// One per day with its EWMA trend (WeightTrend.points), oldest first.
  public let points: [TrendPoint]
  /// The newest weigh-in, for "last 80.4 kg today".
  public let latest: WeighInRow?
  public let weighIns: Int
  /// The last 10, newest first.
  public let recent: [WeighInRow]
  /// Settings → Show Progress photos: off hides Body's Progress photos row.
  public var showPhotos = true
  /// Settings → Body → Show Blood pressure (off by default).
  public var showBloodPressure = false
  /// Read only while it's shown.
  public var bloodPressure: BloodPressureHome?
}

public struct WeighInRow: Sendable, Equatable, Identifiable {
  public let id: String
  public let kg: Double
  public let measuredAt: Date?
  /// As stored, so an edit that keeps the time saves it back unchanged
  /// (the server's microseconds included).
  public let measuredAtText: String
  public let source: String
}

/// The tables a readout is re-read for. Whole tables, read from the schema
/// when the observation starts, so a new table needs nothing here.
struct WatchedTables: DatabaseRegionConvertible {
  /// The phone's own notes (Oura's last fetch, Watch anchors), Oura's
  /// records as sent and the Apple Health ledger, which no screen reads:
  /// written by every Oura fetch or Apple Health send, also one that changed
  /// nothing shown (a ledger write re-ran ~400 ms of open readouts, 2026-12-06).
  static let syncTables = ["local_meta", "oura_documents", "local_apple_health"]
  /// Everything else: a readout may read any of it (a setting can switch a
  /// part on), and a missed table would leave a screen stale.
  static let data = WatchedTables(sync: false)
  static let sync = WatchedTables(sync: true)
  /// Both (Settings → Oura shows the last fetch's time).
  static let all = WatchedTables(sync: nil)

  let sync: Bool?

  func databaseRegion(_ db: Database) throws -> DatabaseRegion {
    let names = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'")
    return try names.filter { sync == nil || Self.syncTables.contains($0) == sync }
      .reduce(DatabaseRegion()) { try $0.union(Table($1).databaseRegion(db)) }
  }
}

public final class Readouts: Sendable {
  let database: LocalDatabase
  /// "Now", replaceable in tests.
  let now: @Sendable () -> Date

  public init(_ database: LocalDatabase, now: @escaping @Sendable () -> Date = { Date() }) {
    self.database = database
    self.now = now
  }

  /// A stream of fresh values: the first at once, then one after every
  /// write that changes the result. Ends when the consuming task ends.
  public typealias Values<T> = AsyncThrowingStream<T, Error>

  ///
  /// The watched tables are fixed up front (`watching`), never worked out
  /// from the fetch: GRDB re-reads a fetch-tracked observation on the
  /// writer's connection inside each commit, so a save on the main thread
  /// waited for every screen's readout (a 4 ms meal log took 380 ms with
  /// Food on screen, 2026-11-12). With fixed tables the re-read runs on a
  /// reader connection after the save has returned.
  func observeValue<T: Sendable & Equatable>(
    watching region: any DatabaseRegionConvertible = WatchedTables.data, _ fetch: @escaping @Sendable (Database) throws -> T
  ) -> Values<T> {
    let observation = ValueObservation.tracking(region: region, fetch: fetch).removeDuplicates()
    let writer = database.writer
    return AsyncThrowingStream { continuation in
      let task = Task {
        do {
          for try await value in observation.values(in: writer) { continuation.yield(value) }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  public func accent() -> Values<String?> {
    observeValue { db in try String.fetchOne(db, sql: "SELECT accent_color FROM profile LIMIT 1") }
  }

  public func food() -> Values<FoodNumbers> {
    let now = now
    return observeValue { db in try Self.food(db, now: now()) }
  }

  public func substances() -> Values<SubstanceNumbers> {
    let now = now
    return observeValue { db in try Self.substances(db, now: now()) }
  }

  public func body() -> Values<BodyNumbers> {
    observeValue { db in try Self.body(db) }
  }

  // MARK: - Queries (static, so tests run them on an in-memory database)

  /// Everything logged on a food day (`food_entries.day`), drinks and
  /// supplement foods included, like the day's total on Food.
  static func foodTotals(_ db: Database, day: String) throws -> FoodTotals {
    let row = try Row.fetchOne(
      db,
      sql: """
        SELECT
          (SELECT COUNT(*) FROM food_entries WHERE day = ?) AS entries,
          COALESCE(SUM(i.grams * i.kcal_100g / 100.0), 0) AS kcal,
          COALESCE(SUM(i.grams * i.protein_100g / 100.0), 0) AS protein,
          COALESCE(SUM(i.grams * i.carbs_100g / 100.0), 0) AS carbs,
          COALESCE(SUM(i.grams * i.fat_100g / 100.0), 0) AS fat
        FROM food_entry_items i JOIN food_entries e ON e.id = i.entry_id
        WHERE e.day = ?
        """, arguments: [day, day])!
    return FoodTotals(
      entries: row["entries"], kcal: row["kcal"], protein: row["protein"], carbs: row["carbs"], fat: row["fat"])
  }

  static func food(_ db: Database, now: Date) throws -> FoodNumbers {
    let day = FoodDay.foodDayKey(now)
    return FoodNumbers(
      day: day,
      food: try foodTotals(db, day: day),
      foods: try Int.fetchOne(
        db, sql: "SELECT COUNT(*) FROM foods WHERE archived = 0 AND deleted_at IS NULL") ?? 0,
      meals: try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM meals WHERE archived = 0") ?? 0)
  }

  /// Intake-log entries (calorie-free caffeine, nicotine, supplements) and
  /// supplement foods whose time falls in today's food day. Caffeine foods
  /// and drinks are food entries and not counted here.
  static func substances(_ db: Database, now: Date) throws -> SubstanceNumbers {
    let day = FoodDay.foodDayKey(now)
    let from = Timestamp.iso(FoodDay.start(of: day))
    let to = Timestamp.iso(FoodDay.start(of: FoodDay.addDays(day, 1)))
    let counts = try Row.fetchAll(
      db,
      sql: """
        SELECT substance, COUNT(*) AS n FROM intake_entries
        WHERE julianday(taken_at) >= julianday(?) AND julianday(taken_at) < julianday(?)
        GROUP BY substance
        """, arguments: [from, to])
    var by: [String: Int] = [:]
    for row in counts { by[row["substance"]] = row["n"] }
    let supplementFoods =
      try Int.fetchOne(
        db,
        sql: """
          SELECT COUNT(*) FROM food_entry_items i JOIN food_entries e ON e.id = i.entry_id
          WHERE e.day = ? AND i.substance = 'supplement'
          """, arguments: [day]) ?? 0
    let lastLog = try String.fetchOne(
      db, sql: "SELECT taken_at FROM intake_entries ORDER BY julianday(taken_at) DESC LIMIT 1")
    let lastNight = try String.fetchOne(
      db, sql: "SELECT day FROM nights ORDER BY julianday(started_at) DESC LIMIT 1")
    return SubstanceNumbers(
      day: day,
      caffeine: by["caffeine"] ?? 0,
      nicotine: by["nicotine"] ?? 0,
      supplements: (by["supplement"] ?? 0) + supplementFoods,
      lastLog: lastLog.flatMap(Timestamp.parse),
      lastNightOut: lastNight)
  }

  static func body(_ db: Database) throws -> BodyNumbers {
    // Every weigh-in, newest first.
    let all = try Row.fetchAll(
      db, sql: "SELECT id, kg, measured_at, source FROM body_weights ORDER BY julianday(measured_at) DESC"
    ).map { row in
      let at: String = row["measured_at"]
      return WeighInRow(
        id: row["id"], kg: row["kg"], measuredAt: Timestamp.parse(at), measuredAtText: at, source: row["source"])
    }
    let counted = all.compactMap { w in w.measuredAt.map { (measuredAt: $0, kg: w.kg) } }
    let showBloodPressure = try Bool.fetchOne(db, sql: "SELECT show_blood_pressure FROM profile LIMIT 1") ?? false
    return BodyNumbers(
      points: WeightTrend.points(counted),
      latest: all.first,
      weighIns: all.count,
      recent: Array(all.prefix(10)),
      showPhotos: try Bool.fetchOne(db, sql: "SELECT show_photos FROM profile LIMIT 1") ?? true,
      showBloodPressure: showBloodPressure,
      bloodPressure: showBloodPressure ? try bloodPressure(db) : nil)
  }
}
