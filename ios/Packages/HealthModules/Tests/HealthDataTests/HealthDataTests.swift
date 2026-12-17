import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

/// The phone's own tables start with `local_` (LocalDatabase.migrator); no
/// server table may.
private let localPrefix = "local_"

func memoryDatabase() throws -> LocalDatabase {
  try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: DatabaseQueue())
}

/// Inserts fixture rows; the change-tracking columns every synced row has
/// (step 1b) are filled in when a fixture leaves them out.
func insert(_ db: Database, _ tableName: String, json: String) throws {
  let table = MirrorSchema.table(tableName)!
  var objects = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [[String: Any]]
  for i in objects.indices {
    objects[i]["updated_at"] = objects[i]["updated_at"] ?? "2026-11-08T07:00:00+00:00"
    objects[i]["change_xid"] = objects[i]["change_xid"] ?? 1
    // The server's default for a column the fixture predates.
    if tableName == "foods" || tableName == "intake_products" { objects[i]["in_insights"] = objects[i]["in_insights"] ?? true }
  }
  for row in try MirrorRows.decode(JSONSerialization.data(withJSONObject: objects), table: table) {
    try db.execute(sql: table.insertSQL, arguments: StatementArguments(row))
  }
}

@Suite struct MirrorSchemaTests {
  @Test func everyTableHasItsPrimaryKeyColumns() {
    for table in MirrorSchema.tables {
      #expect(!table.primaryKey.isEmpty)
      for key in table.primaryKey { #expect(table.columns.contains { $0.name == key }, "\(table.name).\(key)") }
    }
  }

  @Test func serverOnlyTablesAreLeftOut() {
    for name in ["oura_tokens", "oura_oauth_states", "deleted_records", "sync_horizon"] {
      #expect(MirrorSchema.table(name) == nil)
    }
  }

  @Test func noServerTableLooksLocal() {
    #expect(!MirrorSchema.tables.contains { $0.name.hasPrefix(localPrefix) })
  }

  @Test func createsEveryTable() throws {
    let database = try memoryDatabase()
    let names = try database.writer.read { db in
      try String.fetchSet(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'")
    }
    for table in MirrorSchema.tables { #expect(names.contains(table.name)) }
  }

}

/// Step 1c: the mirror tables come from explicit migrations.
@Suite struct MirrorMigrationTests {
  /// MirrorSchema.swift is kept by hand since step 3: fails when it and the
  /// tables the migrations make differ (a column, its type, NOT NULL or the
  /// key), in either direction.
  @Test func migrationsGiveTheHandKeptSchema() throws {
    let database = try memoryDatabase()
    try database.writer.read { db in
      for table in MirrorSchema.tables {
        let info = try Row.fetchAll(db, sql: "PRAGMA table_info(\(table.name.quotedDatabaseIdentifier))")
        let have = info.map { r in [r["name"] as String, r["type"] as String, (r["notnull"] as Int) == 1 ? "NOT NULL" : ""] }
        let want = table.columns.map { [$0.name, $0.sqliteType, $0.notNull ? "NOT NULL" : ""] }
        #expect(have == want, "\(table.name)")
        let pk = info.filter { ($0["pk"] as Int) > 0 }.sorted { ($0["pk"] as Int) < ($1["pk"] as Int) }.map { $0["name"] as String }
        #expect(pk == table.primaryKey, "\(table.name)")
      }
      let made = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'").filter {
        !$0.hasPrefix(localPrefix) && !$0.hasPrefix("grdb_") && !$0.hasPrefix("sqlite_")
      }
      for name in made { #expect(MirrorSchema.table(name) != nil, "\(name) is made by a migration but not in MirrorSchema") }
    }
  }

  /// A phone that ran 1b keeps its download and watermark.
  @Test func adoptsTheTablesOfA1bInstall() throws {
    let queue = try oneBInstall(schema: MirrorMigrations.v1.joined(separator: ";\n"))
    let database = try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: queue)
    #expect(try watermark(database) == "50")
    #expect(try database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM meals") } == 1)
    #expect(try database.writer.read { try String.fetchOne($0, sql: "SELECT value FROM local_meta WHERE key = 'mirror_schema'") } == nil)
  }

  /// One from an older build is rebuilt empty, once, and downloads again.
  @Test func rebuildsAnOlderInstallOnce() throws {
    let queue = try oneBInstall(schema: "older schema")
    let database = try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: queue)
    #expect(try watermark(database) == nil)
    #expect(try database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM meals") } == 0)
    // Reopening runs nothing again.
    try database.writer.write { try $0.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('watermark', '70')") }
    let reopened = try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: queue)
    #expect(try watermark(reopened) == "70")
  }

  /// Late doses step 2: a phone that has the later migrations (this one
  /// sits mid-list, after exercises.secondary_shares) gets the two columns
  /// on its next start, null on the rows it keeps. Only up to the phone's
  /// `oura_documents`: the label history's triggers after it use the columns,
  /// so the columns can't be dropped once those run.
  @Test func halfLifeAndSleepEffectReachAPhoneThatHasTheLaterMigrations() throws {
    let name = "mirror: intake_products/foods.half_life_hours, sleep_effect"
    let queue = try DatabaseQueue()
    try LocalDatabase.migrator.migrate(queue, upTo: "phone: oura_documents")
    try queue.write { db in
      for table in ["intake_products", "foods"] {
        try db.execute(sql: "ALTER TABLE \(table) DROP COLUMN half_life_hours")
        try db.execute(sql: "ALTER TABLE \(table) DROP COLUMN sleep_effect")
      }
      try db.execute(sql: "DELETE FROM grdb_migrations WHERE identifier = ?", arguments: [name])
      try db.execute(
        sql: """
          INSERT INTO intake_products (id, user_id, substance, name, unit, default_dose, content, strength, strength_unit, archived,
            position, created_at, updated_at, change_xid, affects_sleep_hours)
          VALUES ('stim', 'u', 'supplement', 'Stimulant', 'dose', 1, '[]', 100, 'mg', 0, 0,
            '2026-10-01T00:00:00+00:00', '2026-10-01T00:00:00+00:00', 1, 9)
          """)
    }
    try LocalDatabase.migrator.migrate(queue)
    let row = try queue.read {
      try Row.fetchOne($0, sql: "SELECT affects_sleep_hours, half_life_hours, sleep_effect FROM intake_products WHERE id = 'stim'")
    }
    #expect(row?["affects_sleep_hours"] as Double? == 9)
    #expect(row?["half_life_hours"] as Double? == nil && row?["sleep_effect"] as String? == nil)
    #expect(try queue.read { try LocalDatabase.migrator.hasCompletedMigrations($0) })
  }

  /// The 1b sync's watermark, which a rebuild clears.
  private func watermark(_ database: LocalDatabase) throws -> String? {
    try database.writer.read { try String.fetchOne($0, sql: "SELECT value FROM local_meta WHERE key = 'watermark'") }
  }

  /// A file as 1a/1b left it: the first migration, mirror tables made by
  /// the old rebuild-on-change code, a meal and a watermark.
  private func oneBInstall(schema: String) throws -> DatabaseQueue {
    let queue = try DatabaseQueue()
    var old = DatabaseMigrator()
    old.registerMigration("1a local tables") { db in
      try db.execute(
        sql: """
          CREATE TABLE local_meta (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
          CREATE TABLE local_downloads (table_name TEXT PRIMARY KEY NOT NULL, row_count INTEGER NOT NULL, downloaded_at TEXT NOT NULL);
          """)
    }
    try old.migrate(queue)
    try queue.write { db in
      for statement in MirrorMigrations.v1 { try db.execute(sql: statement) }
      try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('mirror_schema', ?)", arguments: [schema])
      try insert(db, "meals", json: #"[{"id":"m1","user_id":"u","name":"Oats","archived":false,"created_at":"2026-11-08T08:00:00+00:00"}]"#)
      try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('downloaded_at', 'x')")
      try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('watermark', '50')")
    }
    return queue
  }
}

@Suite struct MirrorRowsTests {
  @Test func decodesEachKind() throws {
    let rows = try MirrorRows.decode(
      Data(
        #"""
        [{"id":"a","user_id":"u","session_id":"s","exercise_id":"e","position":2,"reps":8,
          "weight_kg":62.5,"is_warmup":false,"rir":null,"created_at":"2026-11-08T10:00:00+00:00",
          "done_at":null,"a_column_from_a_newer_server":1}]
        """#.utf8), table: MirrorSchema.table("sets")!)
    let names = MirrorSchema.table("sets")!.columns.map(\.name)
    let row = Dictionary(uniqueKeysWithValues: zip(names, rows[0]))
    #expect(row["position"] == 2.databaseValue)
    #expect(row["weight_kg"] == 62.5.databaseValue)
    #expect(row["is_warmup"] == false.databaseValue)
    #expect(row["rir"] == .null)
    #expect(row["created_at"] == "2026-11-08T10:00:00+00:00".databaseValue)
  }

  @Test func keepsJsonWithUnknownKeys() throws {
    let rows = try MirrorRows.decode(
      Data(#"[{"id":"w","exercise_ids":["x","y"],"plan":{"custom":{"a":1}}}]"#.utf8),
      table: MirrorSchema.table("workout_sessions")!)
    let names = MirrorSchema.table("workout_sessions")!.columns.map(\.name)
    let row = Dictionary(uniqueKeysWithValues: zip(names, rows[0]))
    #expect(row["exercise_ids"] == #"["x","y"]"#.databaseValue)
    #expect(row["plan"] == #"{"custom":{"a":1}}"#.databaseValue)
  }

  @Test func refusesAWrongType() {
    #expect(throws: MirrorRowError.self) {
      try MirrorRows.decode(Data(#"[{"id":"a","is_warmup":"yes"}]"#.utf8), table: MirrorSchema.table("sets")!)
    }
  }
}

@Suite struct ReadoutTests {
  @Test func todaysFoodAndSubstances() throws {
    let database = try memoryDatabase()
    // 8.11.2026 10:00 Helsinki; the food day is 2026-11-08.
    let now = Timestamp.parse("2026-11-08T08:00:00Z")!
    try database.writer.write { db in
      try insert(
        db, "food_entries",
        json: #"""
          [{"id":"e1","user_id":"u","day":"2026-11-08","name":"Oats","created_at":"2026-11-08T07:00:00+00:00"},
           {"id":"e2","user_id":"u","day":"2026-11-07","name":"Late","created_at":"2026-11-08T00:30:00+00:00"}]
          """#)
      try insert(
        db, "food_entry_items",
        json: #"""
          [{"id":"i1","user_id":"u","entry_id":"e1","position":0,"name":"Oats","grams":80,"kcal_100g":370,
            "protein_100g":13,"carbs_100g":60,"fat_100g":7,"unit":"g","micros_100":{}},
           {"id":"i2","user_id":"u","entry_id":"e1","position":1,"name":"Milk","grams":200,"kcal_100g":40,
            "protein_100g":3.5,"carbs_100g":5,"fat_100g":1,"unit":"ml","micros_100":{}},
           {"id":"i3","user_id":"u","entry_id":"e2","position":0,"name":"Late","grams":100,"kcal_100g":500,
            "protein_100g":10,"carbs_100g":50,"fat_100g":20,"unit":"g","micros_100":{}}]
          """#)
      // 03:30 Helsinki belongs to the previous food day; 05:00 to today.
      try insert(
        db, "intake_entries",
        json: #"""
          [{"id":"c1","user_id":"u","substance":"caffeine","name":"Coffee","unit":"cup","dose":1,"content":{},
            "taken_at":"2026-11-08T01:30:00+00:00","created_at":"2026-11-08T01:30:00+00:00"},
           {"id":"c2","user_id":"u","substance":"caffeine","name":"Coffee","unit":"cup","dose":1,"content":{},
            "taken_at":"2026-11-08T03:00:00.5+00:00","created_at":"2026-11-08T03:00:00+00:00"}]
          """#)
    }
    let food = try database.writer.read { try Readouts.food($0, now: now) }
    #expect(food.day == "2026-11-08")
    #expect(food.food.entries == 1)
    #expect(abs(food.food.kcal - 376) < 1e-9)
    #expect(abs(food.food.protein - 17.4) < 1e-9)
    let substances = try database.writer.read { try Readouts.substances($0, now: now) }
    #expect(substances.caffeine == 1)
  }

  @Test func latestWeight() throws {
    let database = try memoryDatabase()
    try database.writer.write { db in
      try insert(
        db, "body_weights",
        json: #"""
          [{"id":"w1","user_id":"u","measured_at":"2026-11-01T06:00:00+00:00","kg":81.2,"source":"manual","created_at":"2026-11-01T06:00:00+00:00"},
           {"id":"w2","user_id":"u","measured_at":"2026-11-07T06:00:00+00:00","kg":80.85,"source":"manual","created_at":"2026-11-07T06:00:00+00:00"}]
          """#)
    }
    let body = try database.writer.read { try Readouts.body($0) }
    #expect(body.latest?.kg == 80.85)
    #expect(body.weighIns == 2)
  }
}
