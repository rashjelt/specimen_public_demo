// Step 4b's writes: an accepted or declined meal suggestion
// (recordSuggestion) and the goal you saw on a food day (keepGoalSnapshot).
import Foundation
import GRDB
import HealthCore

/// A meal suggestion as stored.
public struct SuggestionRecord: Codable, Equatable, Sendable {
  public struct Item: Codable, Equatable, Sendable {
    public let food_id: String
    public let grams: Double
    public init(foodId: String, grams: Double) {
      food_id = foodId
      self.grams = grams
    }
  }
  public struct Estimate: Codable, Hashable, Sendable {
    public let through: String?
    public let activeSoFar: Double?
    /// Usual bedtime, minutes after noon.
    public let bedtimeMin: Double
    public let raw: Double
    public let correction: Double
    public let goalByBedtime: Double
    public init(through: String?, activeSoFar: Double?, bedtimeMin: Double, raw: Double, correction: Double, goalByBedtime: Double) {
      self.through = through
      self.activeSoFar = activeSoFar
      self.bedtimeMin = bedtimeMin
      self.raw = raw
      self.correction = correction
      self.goalByBedtime = goalByBedtime
    }
  }
  public let id: String
  public let day: String
  public let status: String
  public let mealId: String?
  public let entryId: String?
  public let name: String
  public let items: [Item]
  public let kcal: Double
  public let protein: Double
  public let kcalLeft: Double?
  public let proteinLeft: Double?
  public let estimate: Estimate?

  public init(
    id: String = UUID().uuidString.lowercased(), day: String, accepted: Bool, mealId: String?, entryId: String?, name: String,
    items: [Item], kcal: Double, protein: Double, kcalLeft: Double?, proteinLeft: Double?, estimate: Estimate?
  ) {
    self.id = id
    self.day = day
    status = accepted ? "accepted" : "declined"
    self.mealId = mealId
    self.entryId = entryId
    self.name = name
    self.items = items
    self.kcal = kcal
    self.protein = protein
    self.kcalLeft = kcalLeft
    self.proteinLeft = proteinLeft
    self.estimate = estimate
  }

  /// The same suggestion kept with the log it made (its id is known only
  /// inside the log's write).
  func withEntry(_ entryId: String) -> SuggestionRecord {
    SuggestionRecord(
      id: id, day: day, accepted: status == "accepted", mealId: mealId, entryId: entryId, name: name, items: items, kcal: kcal,
      protein: protein, kcalLeft: kcalLeft, proteinLeft: proteinLeft, estimate: estimate)
  }

  static func round1(_ x: Double?) -> Double? { x.map { jsRound($0 * 10) / 10 } }

  /// The row recordSuggestion upserts.
  var row: [(String, DatabaseValueConvertible?)] {
    let e = estimate
    return [
      ("id", id), ("day", day), ("status", status), ("meal_id", mealId), ("entry_id", entryId), ("name", name),
      ("items", String(decoding: (try? JSONEncoder().encode(items)) ?? Data("[]".utf8), as: UTF8.self)),
      ("kcal", Self.round1(kcal)), ("protein_g", Self.round1(protein)), ("kcal_left", Self.round1(kcalLeft)),
      ("protein_left_g", Self.round1(proteinLeft)), ("activity_through", e?.through),
      ("active_so_far", e?.activeSoFar.map(jsRound)), ("bedtime_min", e.map { jsRound($0.bedtimeMin) }),
      ("expected_raw", e.map { jsRound($0.raw) }), ("correction", e.map { jsRound($0.correction) }),
      ("goal_by_bedtime", e.map { jsRound($0.goalByBedtime) }),
    ]
  }
}

enum GoalWrites {
  /// keepGoalSnapshot's row: kcal rounded, updated_at now.
  static func row(_ s: GoalSnapshot, updatedAt: String) -> [(String, DatabaseValueConvertible?)] {
    let r = { (x: Double?) in x.map { Int(jsRound($0)) } }
    return [
      ("day", s.day), ("kind", s.kind), ("total_kcal", r(s.total_kcal)), ("baseline_kcal", r(s.baseline_kcal)),
      ("resting_kcal", r(s.resting_kcal)), ("resting_from", s.resting_from), ("digestion_kcal", r(s.digestion_kcal)),
      ("adjustment_kcal", r(s.adjustment_kcal)), ("activity_kcal", r(s.activity_kcal)),
      ("activity_source", s.activity_source), ("deficit_kcal", r(s.deficit_kcal)), ("protein_g", s.protein_g),
      ("updated_at", updatedAt),
    ]
  }
}

extension LocalDatabase {
  /// Remembers an accepted or declined suggestion.
  public func recordSuggestion(_ r: SuggestionRecord, now: Date = Date()) throws {
    let userId = userId
    try writer.write { db in try Self.recordSuggestion(db, userId: userId, r, now: now) }
  }

  static func recordSuggestion(_ db: Database, userId: String, _ r: SuggestionRecord, now: Date) throws {
    let stamp = Stored.iso(now)
    let row = r.row + [("user_id", userId), ("created_at", stamp), ("updated_at", stamp), ("change_xid", Int64(0))]
    try db.execute(
      sql: "INSERT OR IGNORE INTO meal_suggestions (\(row.map(\.0).joined(separator: ", "))) VALUES (\(row.map { _ in "?" }.joined(separator: ", ")))",
      arguments: StatementArguments(row.map(\.1)))
  }

  /// Keeps the goal you see today (saved when Food or Today is viewed;
  /// the latest view of the day wins). Nothing is saved when the stored
  /// goal for the day is already the same.
  @discardableResult
  public func keepGoalSnapshot(_ s: GoalSnapshot, now: Date = Date()) throws -> Bool {
    let userId = userId
    return try writer.write { db -> Bool in
      let row = GoalWrites.row(s, updatedAt: Stored.iso(now))
      let compared = row.filter { $0.0 != "updated_at" }
      if let old = try Row.fetchOne(db, sql: "SELECT * FROM daily_goals WHERE day = ?", arguments: [s.day]),
        compared.allSatisfy({ k, v in old[k] as DatabaseValue == (v?.databaseValue ?? .null) })
      {
        return false
      }
      // No table refers to daily_goals, so a replace deletes nothing else.
      let all = row + [("user_id", userId), ("change_xid", Int64(0))]
      try db.execute(
        sql: "INSERT OR REPLACE INTO daily_goals (\(all.map(\.0).joined(separator: ", "))) VALUES (\(all.map { _ in "?" }.joined(separator: ", ")))",
        arguments: StatementArguments(all.map(\.1)))
      return true
    }
  }
}
