// Audit cleanup step 6: the label history keeps a version's half-life and
// effect on sleep, and its rows carry the phone's owner id (the owner is
// read from the first table with a row, which can be a history table).
import Foundation
import GRDB
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let server = "99999999-9999-4999-8999-999999999999"

private func labels(_ db: Database, owner: String) throws {
  try insert(
    db, "foods",
    json: """
      [{"id":"tea","user_id":"\(owner)","name":"Tea","kcal_100g":1,"protein_100g":0,"carbs_100g":0,"fat_100g":0,
        "fiber_100g":null,"default_grams":250,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"ml",
        "micros":[],"substance":"caffeine","abv":null,"serving":250,"kcal_auto":false,
        "half_life_hours":5,"sleep_effect":"positive"}]
      """)
  try insert(
    db, "intake_products",
    json: """
      [{"id":"mel","user_id":"\(owner)","substance":"supplement","name":"Melatonin","unit":"tablet","default_dose":1,
        "content":[],"strength":null,"strength_unit":null,"archived":false,"position":0,
        "created_at":"2026-10-01T00:00:00+00:00","deleted_at":null,"half_life_hours":1,"sleep_effect":"positive"}]
      """)
}

@Suite struct LabelHistoryTests {
  @Test func aRenamedLabelsVersionKeepsItsHalfLifeAndSleepEffect() throws {
    let database = try memoryDatabase()
    try database.writer.write { db in
      try labels(db, owner: user)
      try db.execute(sql: "UPDATE foods SET name = 'Green tea' WHERE id = 'tea'")
      try db.execute(sql: "UPDATE intake_products SET name = 'Melatonin 1 mg' WHERE id = 'mel'")
      for (table, h) in [("foods_history", 5.0), ("intake_products_history", 1.0)] {
        let row = try #require(
          try Row.fetchOne(
            db, sql: "SELECT json_extract(data, '$.half_life_hours') AS h, json_extract(data, '$.sleep_effect') AS e FROM \(table)"))
        #expect(row["h"] as Double? == h, "\(table)")
        #expect(row["e"] as String? == "positive", "\(table)")
      }
    }
  }

  @Test func downloadedVersionsTakeThePhonesOwnerId() async throws {
    let database = try memoryDatabase()
    let table = try #require(MirrorSchema.table("foods_history"))
    let row: [DatabaseValue] = [
      "h1".databaseValue, server.databaseValue, "tea".databaseValue, "2026-11-01T00:00:00Z".databaseValue, "{}".databaseValue,
    ]
    try await ServerDownloads.keepHistory([(table, [row])], into: database)
    let owner = try await database.writer.read { try String.fetchOne($0, sql: "SELECT user_id FROM foods_history") }
    #expect(owner == user)
  }

  @Test func theUpdateRewritesVersionsAlreadyDownloaded() throws {
    let queue = try DatabaseQueue()
    try LocalDatabase.migrator.migrate(queue, upTo: "phone: label history keeps half_life_hours, sleep_effect")
    try queue.write { db in
      try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('owner', ?)", arguments: [user])
      try db.execute(
        sql: "INSERT INTO foods_history (id, user_id, food_id, replaced_at, data) VALUES ('h1', ?, 'tea', '2026-11-01T00:00:00Z', '{}')",
        arguments: [server])
      try db.execute(
        sql: "INSERT INTO intake_products_history (id, user_id, product_id, replaced_at, data) VALUES ('h2', ?, 'mel', '2026-11-01T00:00:00Z', '{}')",
        arguments: [server])
    }
    _ = try LocalDatabase(userId: user, writer: queue)
    let owners = try queue.read { db in
      try String.fetchAll(db, sql: "SELECT user_id FROM foods_history UNION ALL SELECT user_id FROM intake_products_history")
    }
    #expect(owners == [user, user])
  }

  @Test func withNoOwnerYetTheUpdateChangesNothing() throws {
    let queue = try DatabaseQueue()
    try LocalDatabase.migrator.migrate(queue, upTo: "phone: label history keeps half_life_hours, sleep_effect")
    try queue.write { db in
      try db.execute(
        sql: "INSERT INTO foods_history (id, user_id, food_id, replaced_at, data) VALUES ('h1', ?, 'tea', '2026-11-01T00:00:00Z', '{}')",
        arguments: [server])
    }
    try LocalDatabase.migrator.migrate(queue)
    let kept = try queue.read { db in try String.fetchOne(db, sql: "SELECT user_id FROM foods_history") }
    #expect(kept == server)
  }
}
