import Foundation
import GRDB
import Testing

@testable import HealthData

/// A tap's save must not wait for the screens' readouts (2026-11-12: a
/// 4 ms meal log took 380 ms with Food on screen, since every readout was
/// re-read inside the save's commit). On a database file with a pool, as
/// on the phone; the in-memory queue of the other tests has one connection
/// and can't show it.
struct ObservationTests {
  @Test func aSaveReturnsBeforeASlowReadoutIsReadAgain() async throws {
    let path = NSTemporaryDirectory() + "observation-\(UUID().uuidString).sqlite"
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let database = try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: try DatabasePool(path: path))
    // As slow as Food's readout was with months of meals.
    let values = Readouts(database).observeValue { db -> Int in
      Thread.sleep(forTimeInterval: 0.5)
      return try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM body_weights") ?? 0
    }
    var seen = values.makeAsyncIterator()
    #expect(try await seen.next() == 0)

    let start = Date()
    try database.addWeight(kg: 80, day: "2026-11-12")
    #expect(Date().timeIntervalSince(start) < 0.25)
    // And the screen still gets the new value.
    #expect(try await seen.next() == 1)
    try database.close()
  }

  @Test func theSyncsOwnNotesAreWatchedApartFromTheData() throws {
    let database = try memoryDatabase()
    try database.writer.read { db in
      let data = try WatchedTables.data.databaseRegion(db)
      let sync = try WatchedTables.sync.databaseRegion(db)
      let meta = try Table("local_meta").databaseRegion(db)
      let meals = try Table("food_entries").databaseRegion(db)
      func holds(_ region: DatabaseRegion, _ table: DatabaseRegion) -> Bool { region.union(table) == region }
      #expect(!holds(data, meta) && holds(sync, meta))
      #expect(holds(data, meals) && !holds(sync, meals))
    }
  }

  /// An Apple Health send records its ledger after a save; that wakes no
  /// screen's readout (every open tab's re-ran, ~400 ms), a save still does.
  @Test func aLedgerWriteWakesNoReadoutAFoodSaveDoes() async throws {
    let database = try memoryDatabase()
    let fetches = PhoneWrites.Store()
    let values = Readouts(database).observeValue { db -> Int in
      fetches.set(UUID().uuidString, "fetch")
      return try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM food_entries") ?? 0
    }
    var seen = values.makeAsyncIterator()
    #expect(try await seen.next() == 0)
    let user = database.userId
    try await database.writer.write { db in
      try db.execute(sql: "INSERT INTO local_apple_health (key, version, fingerprint, written) VALUES ('k', 1, 'f', '{}')")
    }
    try await database.writer.write { db in
      try insert(
        db, "food_entries",
        json: #"[{"id":"e1","user_id":"\#(user)","day":"2026-12-06","name":"Oats","created_at":"2026-12-06T08:00:00+00:00"}]"#)
    }
    #expect(try await seen.next() == 1)
    // The first read and the save's; a third would be the ledger's.
    #expect(fetches.all().count == 2)
  }
}
