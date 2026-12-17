// Apple Health step 1 on the phone's database: the records read from the
// mirror (blood pressure, food logs, Substances caffeine and supplements),
// the ledger after a write, and an edit and a delete.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z
private let user = "00000000-0000-0000-0000-000000000001"

private func written(_ database: LocalDatabase, _ changes: [AppleHealthChange]) throws {
  var done: [(record: AppleHealthRecord, version: Int64)] = []
  var gone: [String] = []
  for c in changes {
    switch c {
    case .write(let r, let v, _): done.append((r, v))
    case .delete(let key, _): gone.append(key)
    }
  }
  try database.appleHealthWritten(done)
  try database.appleHealthDeleted(keys: gone)
}

private func logged(_ database: LocalDatabase) throws {
  try database.writer.write { db in
    try insert(
      db, "food_entries",
      json: """
        [{"id":"e1","user_id":"\(user)","day":"2026-11-07","name":"Breakfast","meal_id":null,
          "eaten_at":"2026-11-07T06:00:00+00:00","created_at":"2026-11-07T06:05:00+00:00","routine":null},
         {"id":"e2","user_id":"\(user)","day":"2026-11-03","name":"Late log","meal_id":null,
          "eaten_at":null,"created_at":"2026-11-07T06:05:00+00:00","routine":null}]
        """)
    try insert(
      db, "food_entry_items",
      json: """
        [{"id":"i1","user_id":"\(user)","entry_id":"e1","food_id":null,"position":0,"name":"Oats","grams":80,"kcal_100g":370,
          "protein_100g":13,"carbs_100g":60,"fat_100g":7,"fiber_100g":10,"unit":"g",
          "micros_100":[{"key":"iron","name":"Iron","unit":"mg","amount":4.2}],"abv":null,"substance":null,"serving":null,
          "updated_at":"2026-11-07T06:06:00+00:00"},
         {"id":"i2","user_id":"\(user)","entry_id":"e2","food_id":null,"position":0,"name":"Apple","grams":150,"kcal_100g":52,
          "protein_100g":0.3,"carbs_100g":14,"fat_100g":0.2,"fiber_100g":2.4,"unit":"g","micros_100":[],"abv":null,
          "substance":null,"serving":null}]
        """)
    try insert(
      db, "intake_entries",
      json: """
        [{"id":"d1","user_id":"\(user)","product_id":null,"name":"Espresso","substance":"caffeine","dose":2,"unit":"shot",
          "content":[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":63}],"taken_at":"2026-11-07T07:00:00+00:00",
          "created_at":"2026-11-07T07:00:00+00:00"},
         {"id":"n1","user_id":"\(user)","product_id":null,"name":"Snus","substance":"nicotine","dose":1,"unit":"pouch",
          "content":[{"key":"nicotine","name":"Nicotine","unit":"mg","amount":8}],"taken_at":"2026-11-07T08:00:00+00:00",
          "created_at":"2026-11-07T08:00:00+00:00"}]
        """)
  }
}

@Suite struct AppleHealthDataTests {
  @Test func readsEveryKindOnceAndTheLedgerStopsResends() throws {
    let database = try memoryDatabase()
    try logged(database)
    let bp = try database.addBloodPressure(
      systolic: 121, diastolic: 79, pulse: 60, note: nil, measuredAt: "2026-11-07T05:00:00+00:00", now: now)
    let changes = try database.appleHealthChanges()
    let keys = changes.compactMap { c -> String? in if case .write(let r, _, _) = c { r.key } else { nil } }
    // Newest first; nicotine has no Apple Health type.
    #expect(keys == ["intake:d1", "food:e1", "bp:\(bp)", "food:e2"])
    guard case .write(let food, let version, _) = changes[1] else { Issue.record("not a write"); return }
    #expect(food.foodName == "Breakfast")
    // The latest change of the entry and its items.
    #expect(version == Int64(epochMs(Timestamp.parse("2026-11-08T07:00:00+00:00")!)))
    #expect(food.samples.first { $0.type.hasSuffix("Iron") }?.value == 4.2 * (80.0 / 100))
    guard case .write(let espresso, _, _) = changes[0] else { return }
    #expect(espresso.samples.map(\.value) == [126])
    try written(database, changes)
    #expect(try database.appleHealthChanges().isEmpty)
  }

  @Test func aLogWithoutAMealTimeIsAtNoonOfItsDayWhenLoggedLater() throws {
    // Logged on 7.11 for 3.11: noon of 3.11 in Helsinki (10:00 UTC).
    #expect(LocalDatabase.foodTime(day: "2026-11-03", eatenAt: nil, createdAt: "2026-11-07T06:05:00+00:00")
      == Timestamp.parse("2026-11-03T10:00:00+00:00"))
    // Logged the same food day: when it was logged.
    #expect(LocalDatabase.foodTime(day: "2026-11-07", eatenAt: nil, createdAt: "2026-11-07T06:05:00+00:00")
      == Timestamp.parse("2026-11-07T06:05:00+00:00"))
  }

  @Test func anEditIsSentOnceAtAHigherVersionAndADeleteRemovesIt() throws {
    let database = try memoryDatabase()
    let id = try database.addBloodPressure(
      systolic: 121, diastolic: 79, pulse: 60, note: nil, measuredAt: "2026-11-07T05:00:00+00:00", now: now)
    let first = try database.appleHealthChanges()
    try written(database, first)
    guard case .write(_, let v1, _) = first[0] else { return }

    try database.updateBloodPressure(
      id: id, systolic: 125, diastolic: 79, pulse: nil, note: nil, measuredAt: "2026-11-07T05:00:00+00:00",
      now: now.addingTimeInterval(60))
    let edit = try database.appleHealthChanges()
    guard case .write(let r, let v2, let remove) = edit.first, edit.count == 1 else { Issue.record("one write"); return }
    #expect(v2 > v1)
    #expect(r.samples.map(\.value) == [125, 79])
    #expect(remove == ["keho.bp.\(id).HeartRate": AppleHealthMap.heartRate])
    try written(database, edit)

    try database.deleteBloodPressure(id: id, now: now.addingTimeInterval(120))
    let gone = try database.appleHealthChanges()
    guard case .delete(let key, let all) = gone.first, gone.count == 1 else { Issue.record("one delete"); return }
    #expect(key == "bp:\(id)")
    #expect(all.count == 3)  // correlation, systolic, diastolic
    try written(database, gone)
    #expect(try database.appleHealthChanges().isEmpty)
  }

  @Test func connectIsRememberedPerUserDatabase() throws {
    let database = try memoryDatabase()
    #expect(try !database.appleHealthConnected())
    try database.setAppleHealthConnected(at: now)
    #expect(try database.appleHealthConnected())
  }
}
