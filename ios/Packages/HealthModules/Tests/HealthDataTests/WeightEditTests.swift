// Step 2: deleting and editing a weigh-in (deleteWeight, updateWeight).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_000_000)

/// Plain (non-async) database access, usable inside async tests.
private func syncRead<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T {
  try database.writer.read(fetch)
}
private func syncWrite<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T {
  try database.writer.write(update)
}

private func serverWeight(_ id: String, _ kg: Double, at: String = "2026-11-07T10:00:00+00:00") -> String {
  #"{"id":"\#(id)","user_id":"00000000-0000-0000-0000-000000000001","measured_at":"\#(at)","kg":\#(kg),"source":"manual","created_at":"\#(at)","updated_at":"\#(at)","change_xid":10}"#
}

private func phone(_ rows: String...) throws -> LocalDatabase {
  let database = try memoryDatabase()
  try syncWrite(database) { db in try insert(db, "body_weights", json: "[\(rows.joined(separator: ","))]") }
  return database
}

private func weights(_ database: LocalDatabase) throws -> [String: Double] {
  try syncRead(database) { db in
    Dictionary(
      uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT id, kg FROM body_weights").map {
        ($0["id"] as String, $0["kg"] as Double)
      })
  }
}

@Suite struct DeleteWeightTests {
  @Test func goneAtOnce() throws {
    let database = try phone(serverWeight("w1", 81), serverWeight("w2", 80, at: "2026-11-06T10:00:00+00:00"))
    try database.deleteWeight(id: "w1", now: now)
    #expect(try weights(database) == ["w2": 80])
  }

  /// Body's Undo after a grey-number log: the id addWeight returns, deleted,
  /// leaves every row and column as before.
  @Test func aWeighInAddedThenUndoneLeavesTheTableAsItWas() throws {
    let database = try phone(serverWeight("w1", 81), serverWeight("w2", 80.64, at: "2026-11-06T10:00:00+00:00"))
    let all = { try syncRead(database) { try Row.fetchAll($0, sql: "SELECT * FROM body_weights ORDER BY id") } }
    let before = try all()
    let id = try database.addWeight(kg: 80.6, day: FoodDay.dayKey(now), now: now)
    #expect(try weights(database)[id] == 80.6)
    try database.deleteWeight(id: id, now: now)
    #expect(try all() == before)
  }

  @Test func aRefusedWeighInThrowsAndWritesNothing() throws {
    let database = try phone(serverWeight("w1", 81))
    for kg in [0.0, 500, 612] {
      #expect(throws: InputError.self) { try database.addWeight(kg: kg, day: FoodDay.dayKey(now), now: now) }
    }
    #expect(try weights(database) == ["w1": 81])
  }

  @Test func aNewWeighInCanBeDeleted() throws {
    let database = try memoryDatabase()
    try database.addWeight(kg: 80.5, measuredAt: "2026-11-08T07:00:00.000Z", now: now)
    let id = try #require(try weights(database).keys.first)
    try database.deleteWeight(id: id, now: now)
    #expect(try weights(database).isEmpty)
  }
}

@Suite struct BodyReadoutTests {
  @Test func theTrendCountsEveryWeighIn() throws {
    let database = try phone(serverWeight("w1", 81, at: "2026-11-05T05:00:00+00:00"))
    try database.addWeight(kg: 80, measuredAt: "2026-11-06T05:00:00.000Z", now: now)
    let body = try syncRead(database) { try Readouts.body($0) }
    #expect(body.points.map(\.kg) == [81, 80])
    #expect(body.latest?.kg == 80)
    #expect(body.weighIns == 2)
  }

  // Batch E3: a second weigh-in for a past day is added, not put in place of the first.
  @Test func aSecondWeighInForAPastDayIsAdded() throws {
    let database = try phone(serverWeight("w1", 81, at: "2026-11-05T10:00:00+00:00"))
    try database.addWeight(kg: 80.2, day: "2026-11-05", now: now)
    try database.addWeight(kg: 80.6, day: "2026-11-05", now: now)
    #expect(try weights(database).values.sorted() == [80.2, 80.6, 81])
    let times = try syncRead(database) {
      try String.fetchAll($0, sql: "SELECT measured_at FROM body_weights WHERE id <> 'w1' ORDER BY measured_at")
    }
    #expect(times == ["2026-11-05T10:01:00.000Z", "2026-11-05T10:02:00.000Z"])
    let body = try syncRead(database) { try Readouts.body($0) }
    // The trend keeps the day's first; the list shows all three, newest first.
    #expect(body.points.map(\.kg) == [81])
    #expect(body.recent.map(\.kg) == [80.6, 80.2, 81])
  }
}

@Suite struct UpdateWeightTests {
  @Test func changesTheRowInPlace() throws {
    let database = try phone(serverWeight("w1", 81))
    try database.updateWeight(id: "w1", kg: 80.4, measuredAt: "2026-11-07T06:30:00.000Z", now: now)
    #expect(try weights(database) == ["w1": 80.4])
    let at = try syncRead(database) { try String.fetchOne($0, sql: "SELECT measured_at FROM body_weights") }
    #expect(at == "2026-11-07T06:30:00.000Z")
    #expect(throws: InputError.self) { try database.updateWeight(id: "w1", kg: 0, measuredAt: "2026-11-07T06:30:00.000Z") }
  }

  // Batch E2: created_at is when it was logged, also after an edit.
  @Test func aWeighInKeepsWhenItWasLogged() throws {
    let database = try memoryDatabase()
    try database.addWeight(kg: 80.5, measuredAt: "2026-11-06T10:00:00.000Z", now: now)
    let id = try #require(try weights(database).keys.first)
    try database.updateWeight(id: id, kg: 80.1, measuredAt: "2026-11-05T10:00:00.000Z", now: now.addingTimeInterval(3600))
    #expect(try syncRead(database) { try String.fetchOne($0, sql: "SELECT created_at FROM body_weights") } == Stored.iso(now))
    #expect(Array(try weights(database).values) == [80.1])
  }

  // Typed values saved as typed (docs/audit-save-failures-plan.md step 3):
  // the phone used to round a third decimal to two (80.46).
  @Test func aWeighInIsSavedAndChangedAsTyped() throws {
    let database = try memoryDatabase()
    let id = try database.addWeight(kg: 80.456, day: "2026-11-06", now: now)
    #expect(try weights(database) == [id: 80.456])
    try database.updateWeight(id: id, kg: 80.125, measuredAt: "2026-11-06T10:00:00.000Z", now: now)
    #expect(try weights(database) == [id: 80.125])
  }
}
