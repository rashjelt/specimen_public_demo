// The phone's side of writing to Apple Health (docs/apple-health-plan.md
// step 1): what Specimen holds now as Apple Health records (blood pressure,
// food logs, Substances caffeine and supplements) and the phone-only ledger
// of what was written. The AppleHealth target does the HealthKit calls;
// nothing here imports HealthKit. The ledger lives with the user's
// database, so signing out forgets it, and the next connect sends every
// record again at the same versions (Apple Health keeps one of each sync
// identifier, docs/assumed.md).
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  static func registerAppleHealth(in m: inout DatabaseMigrator) {
    m.registerMigration("apple health ledger") { db in
      try db.execute(
        sql: """
          -- What Apple Health holds from Specimen: one row per record (key
          -- "bp:<id>", "food:<id>", "intake:<id>"), the sync version written,
          -- the fingerprint of its samples and their sync identifiers (JSON
          -- object: sync identifier → type).
          CREATE TABLE local_apple_health (
            key TEXT PRIMARY KEY NOT NULL,
            version INTEGER NOT NULL,
            fingerprint TEXT NOT NULL,
            written TEXT NOT NULL
          );
          """)
    }
  }

  // MARK: - Connected

  /// Connect Apple Health was tapped on this phone (for this user).
  public func appleHealthConnected() throws -> Bool {
    try writer.read { db in
      try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'apple_health'") != nil
    }
  }

  public func setAppleHealthConnected(at date: Date = Date()) throws {
    try writer.write { db in
      try db.execute(
        sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('apple_health', ?)", arguments: [Stored.iso(date)])
    }
  }

  /// When something was last written to (or deleted from) Apple Health.
  public func appleHealthWrittenAt() throws -> Date? {
    try writer.read { db in
      try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'apple_health_written'").flatMap(Timestamp.parse)
    }
  }

  public func setAppleHealthWritten(at date: Date) throws {
    try writer.write { db in
      try db.execute(
        sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('apple_health_written', ?)", arguments: [Stored.iso(date)])
    }
  }

  // MARK: - What to send

  /// The changes Apple Health still needs, worked out from one read.
  public func appleHealthChanges() throws -> [AppleHealthChange] {
    try writer.read { db in
      AppleHealthLedger.changes(wanted: try Self.appleHealthRecords(db), ledger: try Self.appleHealthLedger(db))
    }
  }

  /// Records finished writes: version, fingerprint and sync identifiers.
  public func appleHealthWritten(_ done: [(record: AppleHealthRecord, version: Int64)]) throws {
    let rows = try done.map { d in
      (d.record, d.version, String(decoding: try JSONEncoder().encode(d.record.written), as: UTF8.self))
    }
    try writer.write { db in
      for (record, version, written) in rows {
        try db.execute(
          sql: "INSERT OR REPLACE INTO local_apple_health (key, version, fingerprint, written) VALUES (?, ?, ?, ?)",
          arguments: [record.key, version, record.fingerprint, written])
      }
    }
  }

  /// Records finished deletions.
  public func appleHealthDeleted(keys: [String]) throws {
    try writer.write { db in
      for key in keys { try db.execute(sql: "DELETE FROM local_apple_health WHERE key = ?", arguments: [key]) }
    }
  }

  static func appleHealthLedger(_ db: Database) throws -> [String: AppleHealthLedgerEntry] {
    var out: [String: AppleHealthLedgerEntry] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT key, version, fingerprint, written FROM local_apple_health") {
      let text: String = r["written"]
      let written = (try? JSONDecoder().decode([String: String].self, from: Data(text.utf8))) ?? [:]
      let key: String = r["key"]
      out[key] = AppleHealthLedgerEntry(key: key, version: r["version"], fingerprint: r["fingerprint"], written: written)
    }
    return out
  }

  private static func ms(_ iso: String?) -> Int64 {
    iso.flatMap(Timestamp.parse).map { Int64(epochMs($0)) } ?? 0
  }

  static func appleHealthRecords(_ db: Database) throws -> [AppleHealthRecord] {
    var out: [AppleHealthRecord] = []
    for r in try Row.fetchAll(
      db,
      sql: "SELECT b.id, b.measured_at, b.systolic, b.diastolic, b.pulse, b.updated_at FROM blood_pressure_readings b")
    {
      guard let at = Timestamp.parse(r["measured_at"]) else { continue }
      out.append(
        AppleHealthMap.bloodPressure(
          id: r["id"], at: at, updatedMs: ms(r["updated_at"]), systolic: r["systolic"], diastolic: r["diastolic"],
          pulse: r["pulse"]))
    }

    var items: [String: (list: [AppleHealthMap.Item], updated: Int64)] = [:]
    for r in try Row.fetchAll(
      db, sql: "SELECT entry_id, grams, kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, updated_at FROM food_entry_items")
    {
      let item = AppleHealthMap.Item(grams: r["grams"], per100: Readouts.per100(r), micros100: Readouts.microList(r["micros_100"]))
      let entry: String = r["entry_id"]
      items[entry, default: ([], 0)].list.append(item)
      items[entry]!.updated = max(items[entry]!.updated, ms(r["updated_at"]))
    }
    for r in try Row.fetchAll(
      db,
      sql: "SELECT e.id, e.day, e.name, e.eaten_at, e.created_at, e.updated_at FROM food_entries e")
    {
      let id: String = r["id"]
      guard let (list, updated) = items[id], let at = foodTime(day: r["day"], eatenAt: r["eaten_at"], createdAt: r["created_at"])
      else { continue }
      out.append(
        AppleHealthMap.food(id: id, name: r["name"], at: at, updatedMs: max(updated, ms(r["updated_at"])), items: list))
    }

    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT i.id, i.name, i.dose, i.content, i.taken_at, i.updated_at FROM intake_entries i
        WHERE i.substance IN ('caffeine', 'supplement')
        """)
    {
      guard let at = Timestamp.parse(r["taken_at"]) else { continue }
      out.append(
        AppleHealthMap.intake(
          id: r["id"], name: r["name"], at: at, updatedMs: ms(r["updated_at"]), dose: r["dose"],
          content: Readouts.microList(r["content"])))
    }
    return out
  }

  /// A log's moment: its meal time; without one (a past day logged later),
  /// when it was logged if that is in its food day, else 12:00 of that day.
  static func foodTime(day: String, eatenAt: String?, createdAt: String) -> Date? {
    if let eatenAt, let at = Timestamp.parse(eatenAt) { return at }
    if FoodDay.inMealDay(day, createdAt), let at = Timestamp.parse(createdAt) { return at }
    return dateFromMs(FoodDay.zonedToUtcMs(day, 12, 0))
  }
}
