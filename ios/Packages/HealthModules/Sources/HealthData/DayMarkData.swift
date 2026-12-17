// A day marked not logged, for food, substances or both (docs/skip-day-plan.md
// step 1): the phone-only table, its saves and its read. Phone-only (your
// answer 1a), so it lives in LocalDatabase.migrator, never in MirrorSchema;
// backups carry it with the rest of the database.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  static func registerDayMarks(in m: inout DatabaseMigrator) {
    m.registerMigration("day marks") { db in
      try db.execute(
        sql: """
          -- A day whose food, substances or both weren't logged: what was
          -- logged on it stays and isn't counted. At least one flag is on.
          CREATE TABLE local_day_marks (
            day TEXT PRIMARY KEY NOT NULL,
            food INTEGER NOT NULL CHECK (food IN (0, 1)),
            substances INTEGER NOT NULL CHECK (substances IN (0, 1)),
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            CHECK (food = 1 OR substances = 1)
          );
          """)
    }
  }

  /// Marks every day from `from` to `to` (both included) with these flags,
  /// replacing a day's earlier flags. A food mark removes the day's Fasted
  /// answer (a food mark is the firm answer, your 3a). Refused with nothing saved:
  /// neither flag, a malformed day, from after to, a day over 30 days ahead.
  /// One transaction, so a range that fails writes none of its days.
  public func setDayMarks(from: String, to: String, food: Bool, substances: Bool, now: Date = Date()) throws {
    let days: [String]
    do {
      days = try DayMarks.days(from: from, to: to, food: food, substances: substances, today: FoodDay.dayKey(now))
    } catch let r as DayMarks.Refusal {
      throw InputError(description: r.description)
    }
    let at = Stored.iso(now)
    try writer.write { db in
      for day in days {
        try db.execute(
          sql: """
            INSERT INTO local_day_marks (day, food, substances, created_at, updated_at) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT (day) DO UPDATE SET food = excluded.food, substances = excluded.substances, updated_at = excluded.updated_at
            """, arguments: [day, food, substances, at, at])
      }
      if food {
        try db.execute(
          sql: "DELETE FROM food_day_marks WHERE status = 'fasted' AND day >= ? AND day <= ?", arguments: [from, to])
      }
    }
  }

  /// Undo: the day counts again, its logs as they were.
  public func clearDayMark(day: String) throws {
    guard DayMarks.isDay(day) else { throw InputError(description: DayMarks.Refusal.notADay.description) }
    try writer.write { db in try db.execute(sql: "DELETE FROM local_day_marks WHERE day = ?", arguments: [day]) }
  }

  public func dayMarks() throws -> [DayMarkRow] {
    try writer.read { db in try Readouts.dayMarks(db) }
  }

  /// "Count the day again" (answer 5c) and a tab's Undo: these flags come
  /// off the day's mark, the row goes when none is left
  /// (`DayMarks.countingAgain`). Nothing to do on an unmarked day.
  public func countDayAgain(day: String, _ kinds: LogKinds, now: Date = Date()) throws {
    guard DayMarks.isDay(day) else { throw InputError(description: DayMarks.Refusal.notADay.description) }
    try writer.write { db in
      guard let row = try Readouts.dayMarks(db).first(where: { $0.day == day }) else { return }
      if let left = DayMarks.countingAgain(row, kinds) {
        try db.execute(
          sql: "UPDATE local_day_marks SET food = ?, substances = ?, updated_at = ? WHERE day = ?",
          arguments: [left.food, left.substances, Stored.iso(now), day])
      } else {
        try db.execute(sql: "DELETE FROM local_day_marks WHERE day = ?", arguments: [day])
      }
    }
  }
}

/// What marking needs on screen: the marks, and the first logged day (the
/// sheet's earliest, your answer 4a).
public struct DayMarkState: Sendable, Equatable {
  public let rows: [DayMarkRow]
  public let firstLog: String?
  public init(rows: [DayMarkRow], firstLog: String?) {
    self.rows = rows
    self.firstLog = firstLog
  }
}

extension Readouts {
  /// The marks, for the sheet, the not-logged rows and the question before a
  /// log (Substances' own readout has none).
  public func dayMarkState() -> Values<DayMarkState> {
    observeValue { db in try Self.dayMarkState(db) }
  }

  static func dayMarkState(_ db: Database) throws -> DayMarkState {
    let food = try String.fetchOne(db, sql: "SELECT MIN(day) FROM food_entries")
    let intake = try String.fetchOne(db, sql: "SELECT MIN(taken_at) FROM intake_entries")
      .flatMap(Timestamp.parse).map { FoodDay.dayKey($0) }
    return DayMarkState(rows: try dayMarks(db), firstLog: [food, intake].compactMap { $0 }.min())
  }

  /// Every marked day, oldest first (a few rows: read whole).
  static func dayMarks(_ db: Database) throws -> [DayMarkRow] {
    try Row.fetchAll(db, sql: "SELECT day, food, substances FROM local_day_marks ORDER BY day").map {
      DayMarkRow(day: $0["day"], food: $0["food"], substances: $0["substances"])
    }
  }

  /// The days marked not logged for food.
  static func foodMarkedDays(_ db: Database) throws -> Set<String> {
    Set(try String.fetchAll(db, sql: "SELECT day FROM local_day_marks WHERE food = 1"))
  }
}
