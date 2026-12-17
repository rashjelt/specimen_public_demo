// Body's weigh-ins: logged, changed or deleted on the phone. The same
// instant replaces that weigh-in (one per source and time, the table's
// unique key); Body's `addWeight(kg:day:)` picks a free one.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// Logs a manual weigh-in at `measuredAt`. Returns its id.
  @discardableResult
  public func addWeight(kg: Double, measuredAt: String, now: Date = Date()) throws -> String {
    guard WeighIn.isValid(kg) else { throw InputError(description: WeighIn.outOfRange) }
    let userId = userId
    return try writer.write { db in
      let existing = try Row.fetchOne(
        db,
        sql: """
          SELECT id, created_at, change_xid FROM body_weights
          WHERE source = 'manual' AND julianday(measured_at) = julianday(?) LIMIT 1
          """, arguments: [measuredAt])
      let id: String = existing?["id"] ?? UUID().uuidString.lowercased()
      let stamp = Stored.iso(now)
      // No table refers to body_weights, so a replace deletes nothing else.
      try db.execute(
        sql: """
          INSERT OR REPLACE INTO body_weights (id, user_id, measured_at, kg, source, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, 'manual', ?, ?, ?)
          """,
        arguments: [
          id, userId, measuredAt, kg, (existing?["created_at"] as String?) ?? stamp, stamp, (existing?["change_xid"] as Int64?) ?? 0,
        ])
      return id
    }
  }

  /// A weigh-in typed for `day` (Body): today at this moment, a past day
  /// at a time none of its weigh-ins has, so it is added to them.
  @discardableResult
  public func addWeight(kg: Double, day: String, now: Date = Date()) throws -> String {
    let taken = try writer.read { db in
      try String.fetchAll(
        db, sql: "SELECT measured_at FROM body_weights WHERE source = 'manual' AND substr(measured_at, 1, 10) = ?",
        arguments: [day])
    }.compactMap(Timestamp.parse)
    return try addWeight(kg: kg, measuredAt: WeighIn.measuredAt(day: day, now: now, taken: taken), now: now)
  }

  /// Deletes a weigh-in.
  public func deleteWeight(id: String, now: Date = Date()) throws {
    try writer.write { db in
      try db.execute(sql: "DELETE FROM body_weights WHERE id = ?", arguments: [id])
    }
  }

  /// Changes a weigh-in's kg and time.
  public func updateWeight(id: String, kg: Double, measuredAt: String, now: Date = Date()) throws {
    guard WeighIn.isValid(kg) else { throw InputError(description: WeighIn.outOfRange) }
    try writer.write { db in
      try db.execute(
        sql: "UPDATE body_weights SET kg = ?, measured_at = ?, updated_at = ? WHERE id = ?",
        arguments: [kg, measuredAt, Stored.iso(now), id])
    }
  }
}
