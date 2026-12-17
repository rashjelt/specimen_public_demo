// Apple Health step 3 on the phone's database: where the import stands,
// which deletions are Specimen's, the import saved on the phone, and the
// Watch's workouts left out of the gym streak and
// the Last week review's runs.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z

@Test func theFirstImportReaches180DaysBackAndKeepsThatStart() throws {
  let database = try memoryDatabase()
  let from = try database.watchImportFrom(now: now)
  #expect(now.timeIntervalSince(from) == 180 * 86_400)
  #expect(abs(try database.watchImportFrom(now: now.addingTimeInterval(86_400)).timeIntervalSince(from)) < 0.001)
}

@Test func anchorsAndTheLatestSampleAreKeptPerType() throws {
  let database = try memoryDatabase()
  #expect(try database.watchAnchor("workout") == nil)
  try database.setWatchAnchor("workout", Data([1, 2, 3]))
  #expect(try database.watchAnchor("workout") == Data([1, 2, 3]))
  #expect(try database.watchAnchor("vo2_max") == nil)

  try database.noteWatchLatest(WatchLatest(at: now, hardware: "Watch7,1"))
  try database.noteWatchLatest(WatchLatest(at: now.addingTimeInterval(-60), hardware: "Watch6,1"))
  #expect(try database.watchLatest() == WatchLatest(at: now, hardware: "Watch7,1"))
  try database.noteWatchLatest(WatchLatest(at: now.addingTimeInterval(60), hardware: "Watch7,2"))
  #expect(try database.watchLatest()?.hardware == "Watch7,2")
}

@Test func onlyDeletionsOfRowsSpecimenSavedAreSent() throws {
  let database = try memoryDatabase()
  try database.writer.write { db in
    try insert(
      db, "workouts",
      json: """
        [{"id":"6f1c2a3e-0000-4000-8000-000000000001","user_id":"\(user)","source":"apple_health","kind":"strength",
          "activity":"Traditional Strength Training","started_at":"2026-11-07T16:10:00+00:00","ended_at":null,
          "duration_s":3480,"distance_m":null,"active_kcal":373,"avg_hr":118,"max_hr":157,"intensity":null,
          "created_at":"2026-11-07T12:10:00+00:00","oura_id":null},
         {"id":"6f1c2a3e-0000-4000-8000-000000000009","user_id":"\(user)","source":"oura","kind":"strength",
          "activity":"strength_training","started_at":"2026-11-07T16:10:00+00:00","ended_at":null,
          "duration_s":3480,"distance_m":null,"active_kcal":300,"avg_hr":null,"max_hr":null,"intensity":null,
          "created_at":"2026-11-07T12:10:00+00:00","oura_id":"x"}]
        """)
    try insert(
      db, "watch_readings",
      json: """
        [{"id":"aa00aa00-0000-4000-8000-000000000002","user_id":"\(user)","kind":"vo2_max",
          "measured_at":"2026-11-07T07:00:00+00:00","ended_at":null,"value":41.2,"device":"Watch7,1",
          "created_at":"2026-11-07T08:00:00+00:00"}]
        """)
  }
  let ids = try database.watchSavedIds(among: [
    "6F1C2A3E-0000-4000-8000-000000000001", "6F1C2A3E-0000-4000-8000-000000000009",
    "AA00AA00-0000-4000-8000-000000000002", "BB00BB00-0000-4000-8000-000000000003",
  ])
  #expect(ids == ["6f1c2a3e-0000-4000-8000-000000000001", "aa00aa00-0000-4000-8000-000000000002"])
}

/// Step 3: the import saves on the phone. A re-import keeps when the row
/// was first saved; a deletion in Apple Health removes it.
@Test func theImportSavesOnThePhone() throws {
  let database = try memoryDatabase()
  let w = try #require(
    WatchImport.row(
      WatchWorkoutSample(
        id: "6F1C2A3E-0000-4000-8000-000000000001", activity: "Running", start: now, end: now.addingTimeInterval(1800),
        durationS: 1800, distanceM: 5000, activeKcal: 300, avgHr: 150, maxHr: 170, model: "Watch", hardware: "Watch7,1")))
  let r = try #require(
    WatchImport.row(
      WatchReadingSample(id: "X", kind: .wristTemperature, start: now, end: now, value: 35.82, model: "Watch", hardware: nil)))
  try database.storeWatch(workouts: [w], readings: [r], deleted: [], now: now)
  try database.storeWatch(workouts: [w], readings: [], deleted: [], now: now.addingTimeInterval(60))
  let run = try #require(try database.writer.read { try Row.fetchOne($0, sql: "SELECT * FROM runs") })
  #expect(run["id"] as String == "6f1c2a3e-0000-4000-8000-000000000001" && run["source"] as String == "apple_health")
  #expect(run["distance_m"] as Int == 5000 && run["ended_at"] as String == "2026-11-07T21:50:00.000Z")
  #expect(run["created_at"] as String == Stored.iso(now) && run["updated_at"] as String == Stored.iso(now.addingTimeInterval(60)))
  let reading = try #require(try database.writer.read { try Row.fetchOne($0, sql: "SELECT * FROM watch_readings") })
  #expect(reading["id"] as String == "x" && reading["kind"] as String == "wrist_temperature" && reading["value"] as Double == 35.82)
  try database.storeWatch(workouts: [], readings: [], deleted: ["6F1C2A3E-0000-4000-8000-000000000001", "X"], now: now)
  #expect(try database.writer.read { try Int.fetchOne($0, sql: "SELECT (SELECT COUNT(*) FROM runs) + (SELECT COUNT(*) FROM watch_readings)") } == 0)
}

@Test func watchRunsStayOutOfTheLastWeekReview() throws {
  let database = try memoryDatabase()
  try database.writer.write { db in
    try insert(
      db, "runs",
      json: """
        [{"id":"r1","user_id":"\(user)","started_at":"2026-11-05T07:00:00+00:00","distance_m":5000,"duration_s":1800,
          "avg_hr":150,"source":"apple_health","created_at":"2026-11-05T08:00:00+00:00","active_kcal":300,"max_hr":170,
          "ended_at":null,"oura_id":null},
         {"id":"r2","user_id":"\(user)","started_at":"2026-11-06T07:00:00+00:00","distance_m":5000,"duration_s":1800,
          "avg_hr":null,"source":"oura","created_at":"2026-11-06T08:00:00+00:00","active_kcal":300,"max_hr":null,
          "ended_at":null,"oura_id":"o"}]
        """)
  }
  let times = try database.writer.read { try Readouts.activityTimes($0, since: "2026-11-01T00:00:00+00:00") }
  #expect(times.runs == ["2026-11-06T07:00:00+00:00"])
  #expect(times.sessions.isEmpty)
}
