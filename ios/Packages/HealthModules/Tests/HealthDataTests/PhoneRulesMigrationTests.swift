// Local-first plan step 3: the update that makes the phone keep the saves
// (PhoneRulesMigration), the 90-day purge and the folder leaving the
// account. Each runs once on a real phone, so a mistake would lose data
// without anyone seeing it.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"

/// A database as step 2 left it: every migration before step 3's.
private func beforeStep3() throws -> DatabaseQueue {
  let queue = try DatabaseQueue()
  try LocalDatabase.migrator.migrate(queue, upTo: "apple health ledger")
  return queue
}

private func scratch() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("phone-rules-\(UUID().uuidString)", isDirectory: true)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func count(_ db: Database, _ sql: String) throws -> Int { try Int.fetchOne(db, sql: sql) ?? 0 }

@Suite struct PhoneRulesMigrationTests {
  /// Rows stay, unsent saves are undone as Discard did and listed once, the
  /// outbox goes, and a copy is taken first.
  @Test func keepsTheRowsAndUndoesWhatWasntSent() throws {
    let queue = try beforeStep3()
    try queue.write { db in
      try insert(
        db, "body_weights",
        json: #"[{"id":"w1","user_id":"\#(user)","measured_at":"2026-11-01T05:00:00+00:00","kg":80,"source":"manual","created_at":"2026-11-01T05:00:00+00:00"}]"#)
      let server = try Row.fetchOne(db, sql: "SELECT * FROM body_weights WHERE id = 'w1'")!
      try db.execute(sql: "UPDATE body_weights SET kg = 81 WHERE id = 'w1'")
      try insert(
        db, "meals",
        json: #"[{"id":"m1","user_id":"\#(user)","name":"Oats","archived":false,"created_at":"2026-11-08T08:00:00+00:00"},{"id":"m2","user_id":"\#(user)","name":"Eggs","archived":false,"created_at":"2026-11-08T08:00:00+00:00"}]"#)
      try db.execute(
        sql: """
          INSERT INTO local_outbox (id, position, kind, args, queued_at) VALUES
            ('o1', 1, 'updateWeight', '{"kg":81}', '2026-11-08T08:00:00Z'),
            ('o2', 2, 'saveMeal', '{"name":"Eggs"}', '2026-11-08T08:00:00Z');
          INSERT INTO local_outbox_rows (item_id, table_name, row_key) VALUES ('o1', 'body_weights', '["w1"]'), ('o2', 'meals', '["m2"]');
          """)
      try db.execute(
        sql: "INSERT INTO local_server_copies (table_name, row_key, row) VALUES ('body_weights', '[\"w1\"]', ?), ('meals', '[\"m2\"]', NULL)",
        arguments: [RowCodec.encode(Array(server.databaseValues))])
    }
    let copies = try scratch()
    defer { try? FileManager.default.removeItem(at: copies) }
    let database = try LocalDatabase(userId: user, writer: queue, copies: copies)

    try queue.read { (db: Database) throws in
      #expect(try Double.fetchOne(db, sql: "SELECT kg FROM body_weights WHERE id = 'w1'") == 80)
      #expect(try String.fetchAll(db, sql: "SELECT id FROM meals") == ["m1"])
      for gone in ["local_outbox", "local_outbox_rows", "local_server_copies", "local_downloads"] {
        #expect(try !db.tableExists(gone), "\(gone)")
      }
      for made in ["foods_history", "intake_products_history"] { #expect(try db.tableExists(made), "\(made)") }
      #expect(try count(db, "SELECT COUNT(*) FROM sqlite_master WHERE type = 'trigger'") == MirrorRules.triggers.count)
    }
    #expect(try database.undoneSaves() == ["Weight changed to 81 kg", "Saved meal: Eggs"])
    try database.clearUndoneSaves()
    #expect(try database.undoneSaves().isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: copies.path).filter { $0.hasSuffix(".sqlite") }.count == 1)
  }

  /// A row that breaks a server rule stops the update: nothing changes, the
  /// copy stays, and the app is told (it opens on the failed-change text).
  @Test func aRowBreakingARuleStopsTheUpdateAndChangesNothing() throws {
    let queue = try beforeStep3()
    try queue.write { db in
      try insert(
        db, "intake_routine_skips",
        json: #"[{"id":"k1","user_id":"\#(user)","routine":"morning","day":"2026-11-05","created_at":"2026-11-05T06:00:00+00:00"}]"#)
      try db.execute(sql: "INSERT INTO local_outbox (id, position, kind, args, queued_at) VALUES ('o1', 1, 'saveProfile', '{}', 'x')")
    }
    let copies = try scratch()
    defer { try? FileManager.default.removeItem(at: copies) }
    #expect(throws: LocalDatabase.ChangeFailed.self) { try LocalDatabase(userId: user, writer: queue, copies: copies) }
    try queue.read { (db: Database) throws in
      #expect(try !LocalDatabase.migrator.appliedIdentifiers(db).contains(PhoneRulesMigration.identifier))
      #expect(try String.fetchOne(db, sql: "SELECT routine FROM intake_routine_skips") == "morning")
      #expect(try count(db, "SELECT COUNT(*) FROM local_outbox") == 1)
      #expect(try UndoneSaves.read(db).isEmpty)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: copies.path).filter { $0.hasSuffix(".sqlite") }.count == 1)
  }

  /// The copied rules refuse what the server refused: a check, a foreign
  /// key (at the commit) and a unique key.
  @Test func theRulesRefuse() throws {
    let database = try memoryDatabase()
    #expect(throws: DatabaseError.self) {
      try database.writer.write { db in
        try insert(
          db, "intake_routine_skips",
          json: #"[{"id":"k1","user_id":"\#(user)","routine":"morning","day":"2026-11-05","created_at":"2026-11-05T06:00:00+00:00"}]"#)
      }
    }
    #expect(throws: DatabaseError.self) {
      try database.writer.write { db in
        try insert(
          db, "sets",
          json: #"[{"id":"x1","user_id":"\#(user)","session_id":"none","exercise_id":"none","position":0,"reps":8,"weight_kg":60,"is_warmup":false,"created_at":"2026-11-05T08:00:00+00:00"}]"#)
      }
    }
    func weight(_ id: String) -> String {
      #"[{"id":"\#(id)","user_id":"\#(user)","measured_at":"2026-11-01T05:00:00+00:00","kg":80,"source":"manual","created_at":"2026-11-01T05:00:00+00:00"}]"#
    }
    try database.writer.write { db in try insert(db, "body_weights", json: weight("w1")) }
    #expect(throws: DatabaseError.self) { try database.writer.write { db in try insert(db, "body_weights", json: weight("w2")) } }
    #expect(try database.writer.read { try count($0, "SELECT COUNT(*) FROM body_weights") } == 1)
    try database.writer.read { (db: Database) throws in
      #expect(try count(db, "SELECT COUNT(*) FROM intake_routine_skips") == 0)
      #expect(try count(db, "SELECT COUNT(*) FROM sets") == 0)
    }
  }
}

/// The 12 checks translated by hand (`scripts/phone-rules.mts` HAND), as the
/// phone applies them: each value the server's check takes or refuses is
/// taken or refused here. A check refuses only when it's false (NULL passes).
@Suite struct HandTranslatedCheckTests {
  /// The check on `table` containing `marker`, run on one row of values.
  private func passes(_ table: String, _ marker: String, _ row: [String: DatabaseValueConvertible?]) throws -> Bool {
    let rules = try #require(MirrorRules.tables.first { $0.table == table })
    let check = try #require(rules.checks.first { $0.contains(marker) }, "\(table): \(marker)")
    let names = Array(row.keys)
    let select = names.map { "? AS \($0.quotedDatabaseIdentifier)" }.joined(separator: ", ")
    let result = try DatabaseQueue().read { db in
      try DatabaseValue.fetchOne(db, sql: "SELECT (\(check)) FROM (SELECT \(select))", arguments: StatementArguments(names.map { row[$0]! }))
    }
    return Int64.fromDatabaseValue(result ?? .null) != 0
  }

  @Test func alcoholNeedsItsStrength() throws {
    #expect(try !passes("foods", "'alcohol'", ["substance": "alcohol", "abv": nil]))
    #expect(try passes("foods", "'alcohol'", ["substance": "alcohol", "abv": 5.2]))
    #expect(try passes("foods", "'alcohol'", ["substance": "caffeine", "abv": nil]))
    #expect(try passes("foods", "'alcohol'", ["substance": nil, "abv": nil]))
  }

  @Test func aBarcodeIs8To14Digits() throws {
    for ok in ["12345678", "12345678901234", nil] { #expect(try passes("foods", "barcode", ["barcode": ok]), "\(ok ?? "nil")") }
    for bad in ["1234567", "123456789012345", "1234a678", "1234 678", ""] {
      #expect(try !passes("foods", "barcode", ["barcode": bad]), "\(bad)")
    }
  }

  @Test func aRecipeIsAListOfAtMost100() throws {
    let list = { (n: Int) in "[" + Array(repeating: #"{"food_id":"x","grams":1}"#, count: n).joined(separator: ",") + "]" }
    for ok in [nil, "[]", list(100)] { #expect(try passes("foods", "recipe", ["recipe": ok])) }
    for bad in ["{}", "3", list(101)] { #expect(try !passes("foods", "recipe", ["recipe": bad]), "\(bad.prefix(10))") }
  }

  @Test func aListItemIsOneItemOrOneFood() throws {
    for table in ["intake_routine_items", "intake_routine_schedules"] {
      #expect(try passes(table, "IS NOT NULL", ["product_id": "p", "food_id": nil]))
      #expect(try passes(table, "IS NOT NULL", ["product_id": nil, "food_id": "f"]))
      #expect(try !passes(table, "IS NOT NULL", ["product_id": nil, "food_id": nil]))
      #expect(try !passes(table, "IS NOT NULL", ["product_id": "p", "food_id": "f"]))
    }
    // A skip outlives its item (both null), never both.
    #expect(try passes("intake_routine_skips", "IS NOT NULL", ["product_id": nil, "food_id": nil]))
    #expect(try !passes("intake_routine_skips", "IS NOT NULL", ["product_id": "p", "food_id": "f"]))
  }

  @Test func photoCyclesStartOnAMondayAtAClockTime() throws {
    #expect(try passes("photo_settings", "cycle_start", ["cycle_start": "2026-11-23"]))  // a Monday
    #expect(try passes("photo_settings", "cycle_start", ["cycle_start": nil]))
    for bad in ["2026-11-22", "2026-11-24"] { #expect(try !passes("photo_settings", "cycle_start", ["cycle_start": bad]), "\(bad)") }
    for ok in ["08:00", "23:59", "29:00"] { #expect(try passes("photo_settings", "reminder_time", ["reminder_time": ok]), "\(ok)") }
    for bad in ["8:00", "08:60", "08:00:00", "3a:00", "30:00"] {
      #expect(try !passes("photo_settings", "reminder_time", ["reminder_time": bad]), "\(bad)")
    }
  }

  @Test func anAccentColorIsSixLowercaseHexDigits() throws {
    #expect(try passes("profile", "accent_color", ["accent_color": "#ff9500"]))
    #expect(try passes("profile", "accent_color", ["accent_color": nil]))
    for bad in ["#FF9500", "ff9500", "#ff950", "#ff95000", "#gg9500"] {
      #expect(try !passes("profile", "accent_color", ["accent_color": bad]), "\(bad)")
    }
  }

  /// Times compared as times, whatever their text: the phone keeps both
  /// `+00:00` and `.000Z`.
  @Test func anEndIsNotBeforeItsStart() throws {
    let start = "2026-11-21T20:00:00+00:00"
    for column in ["ended_at", "end_at"] {
      #expect(try passes("nights", "julianday(\(column))",["started_at": start, column: "2026-11-21T20:00:00.000Z"]))
      #expect(try passes("nights", "julianday(\(column))",["started_at": start, column: "2026-11-21T23:30:00+02:00"]))
      #expect(try passes("nights", "julianday(\(column))",["started_at": start, column: nil]))
      #expect(try !passes("nights", "julianday(\(column))",["started_at": start, column: "2026-11-21T19:59:59.000Z"]))
      #expect(try !passes("nights", "julianday(\(column))",["started_at": start, column: "2026-11-21T21:30:00+02:00"]))
    }
    #expect(try passes("sleep_segments", "julianday", ["start_at": start, "end_at": "2026-11-21T20:00:01Z"]))
    #expect(try !passes("sleep_segments", "julianday", ["start_at": start, "end_at": "2026-11-21T20:00:00.000Z"]))
  }
}

/// Opt-in: the update on a copy of a database taken off the phone
/// (`PHONE_COPY=<health.sqlite>`, read only; the run uses its own copy):
/// every row passes the rules and every table keeps its rows.
@Suite struct PhoneCopyTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["PHONE_COPY"] != nil))
  func theUpdateRunsOnAPhonesData() throws {
    let source = try DatabaseQueue(path: ProcessInfo.processInfo.environment["PHONE_COPY"]!, configuration: {
      var c = Configuration()
      c.readonly = true
      return c
    }())
    let folder = try scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let queue = try DatabaseQueue(path: folder.appendingPathComponent("health.sqlite").path)
    try source.backup(to: queue)
    let before = try queue.read { db in
      try Dictionary(uniqueKeysWithValues: MirrorSchema.tables.filter { try db.tableExists($0.name) }.map {
        ($0.name, try count(db, "SELECT COUNT(*) FROM \($0.name.quotedDatabaseIdentifier)"))
      })
    }
    let started = Date()
    let database = try LocalDatabase(userId: user, writer: queue, copies: folder.appendingPathComponent("copies"))
    print("PHONE_COPY: update took \(Date().timeIntervalSince(started)) s; undone: \(try database.undoneSaves())")
    try queue.read { (db: Database) throws in
      for (table, rows) in before {
        #expect(try count(db, "SELECT COUNT(*) FROM \(table.quotedDatabaseIdentifier)") == rows, "\(table)")
      }
      #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
      #expect(try LocalDatabase.migrator.hasCompletedMigrations(db))
      print("PHONE_COPY: \(before.values.reduce(0, +)) rows in \(before.count) tables kept")
    }
  }
}

@Suite struct PurgeDeletedTests {
  private let now = Timestamp.parse("2026-11-23T12:00:00Z")!

  /// 90 days after its delete a substance item goes, its list entries with
  /// it; a skip keeps the item's name. A newer delete, and a deleted food
  /// that isn't a substance, stay.
  @Test func anItemDeletedLongAgoGoesWithItsListEntries() throws {
    let database = try memoryDatabase()
    try database.writer.write { db in
      try insert(
        db, "intake_products",
        json: """
          [{"id":"old","user_id":"\(user)","substance":"supplement","name":"Zinc","unit":"dose","default_dose":1,"content":[],
            "archived":true,"position":0,"created_at":"2026-01-01T00:00:00+00:00","deleted_at":"2026-08-01T00:00:00+00:00"},
           {"id":"new","user_id":"\(user)","substance":"supplement","name":"Iron","unit":"dose","default_dose":1,"content":[],
            "archived":true,"position":1,"created_at":"2026-01-01T00:00:00+00:00","deleted_at":"2026-11-01T00:00:00+00:00"}]
          """)
      try insert(
        db, "foods",
        json: """
          [{"id":"cola","user_id":"\(user)","name":"Cola","kcal_100g":40,"protein_100g":0,"carbs_100g":10,"fat_100g":0,"default_grams":330,
            "archived":true,"created_at":"2026-01-01T00:00:00+00:00","unit":"ml","micros":[],"substance":"caffeine","serving":330,"kcal_auto":false,
            "deleted_at":"2026-08-01T00:00:00+00:00"},
           {"id":"bread","user_id":"\(user)","name":"Bread","kcal_100g":250,"protein_100g":8,"carbs_100g":45,"fat_100g":3,"default_grams":40,
            "archived":true,"created_at":"2026-01-01T00:00:00+00:00","unit":"g","micros":[],"substance":null,"serving":null,"kcal_auto":false,
            "deleted_at":"2026-08-01T00:00:00+00:00"}]
          """)
      try insert(
        db, "intake_routine_items",
        json: #"[{"id":"am1","user_id":"\#(user)","routine":"am","product_id":"old","food_id":null,"position":0,"created_at":"2026-01-01T00:00:00+00:00"}]"#)
      try insert(
        db, "intake_routine_skips",
        json: #"[{"id":"k1","user_id":"\#(user)","routine":"am","product_id":"old","food_id":null,"day":"2026-07-01","created_at":"2026-07-01T06:00:00+00:00"}]"#)
    }
    #expect(try database.purgeDeleted(now: now) == 2)
    try database.writer.read { db in
      #expect(try String.fetchAll(db, sql: "SELECT id FROM intake_products") == ["new"])
      #expect(try String.fetchAll(db, sql: "SELECT id FROM foods") == ["bread"])
      #expect(try count(db, "SELECT COUNT(*) FROM intake_routine_items") == 0)
      let skip = try #require(try Row.fetchOne(db, sql: "SELECT product_id, name FROM intake_routine_skips"))
      #expect(skip["product_id"] as String? == nil && skip["name"] as String == "Zinc")
    }
    #expect(try database.purgeDeleted(now: now) == 0)
  }
}

@Suite struct PhoneFolderTests {
  /// Sign-out keeps the data: the folder that was the account's becomes the
  /// phone's in one rename, everything in it unchanged; an existing phone
  /// folder is never overwritten; the demo keeps its own.
  @Test func theAccountsFolderBecomesThePhones() throws {
    let base = try scratch()
    defer { try? FileManager.default.removeItem(at: base) }
    let users = base.appendingPathComponent("Users", isDirectory: true)
    let old = users.appendingPathComponent(user, isDirectory: true)
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("rows".utf8).write(to: old.appendingPathComponent("health.sqlite"))

    let phone = try LocalDatabase.folder(for: user, in: base, create: true)
    #expect(phone.lastPathComponent == LocalDatabase.phoneFolderName)
    #expect(try Data(contentsOf: phone.appendingPathComponent("health.sqlite")) == Data("rows".utf8))
    #expect(!FileManager.default.fileExists(atPath: old.path))

    // Another account's old folder doesn't replace it.
    let other = users.appendingPathComponent("00000000-0000-0000-0000-000000000002", isDirectory: true)
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try Data("theirs".utf8).write(to: other.appendingPathComponent("health.sqlite"))
    _ = try LocalDatabase.folder(for: "00000000-0000-0000-0000-000000000002", in: base, create: true)
    #expect(try Data(contentsOf: phone.appendingPathComponent("health.sqlite")) == Data("rows".utf8))

    let demo = try LocalDatabase.folder(for: Demo.userId, in: base, create: false)
    #expect(demo.deletingLastPathComponent() == users)
  }
}
