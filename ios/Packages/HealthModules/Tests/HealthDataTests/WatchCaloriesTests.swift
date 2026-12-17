// Watch calories through the whole reader (workout polish 6a, 2026-11-26):
// a workout started on the Watch is matched to the Watch's stretch from its
// Start, one logged on the phone from its first ✓. Expected values worked
// by hand in docs/decisions.md 2026-11-26 "Watch calories", the gym part
// by sets since "food-gym step C" (2026-12-08).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let worn = String(repeating: "2", count: 288)

/// 5 Nov in Helsinki (UTC+2): 17:00 is 15:00Z.
private func at(_ hm: String) -> String { "2026-11-05T\(hm):00+00:00" }
private func date(_ hm: String) -> Date { Timestamp.parse(at(hm))! }

private func json(_ o: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) }

/// Oura from 20 Oct: 500 kcal a day over 48 half hours of rest 1 and active 1,
/// worn all day; on 5 Nov the Watch's stretch 17:00–17:52 at 2 MET, usual 0.
/// 80 kg; the workout is two bench sets: 80 × 0.085 × 2 = 13.6 kcal.
private func seeded(weighedOn: String = "2026-10-01") throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    var days: [[String: Any]] = []
    var d = "2026-10-20"
    while d <= "2026-11-07" {
      defer { d = FoodDay.addDays(d, 1) }
      var row: [String: Any] = [
        "user_id": user, "day": d, "raw": [:], "synced_at": "\(d)T20:00:00+00:00", "steps": 8000, "active_kcal": 500,
        "total_kcal": 2300, "class_5_min": worn,
        "activity_halfhours": ["rest": Array(repeating: 1.0, count: 48), "active": Array(repeating: 1.0, count: 48)],
      ]
      if d == "2026-11-05" {
        row["flat_stretches"] = ["stretches": [["start": at("15:00"), "end": at("15:52"), "met": 2]], "usual": 0]
      }
      days.append(row)
    }
    try insert(db, "oura_daily", json: json(days))
    try insert(
      db, "body_weights",
      json: #"[{"id":"w1","user_id":"\#(user)","measured_at":"\#(weighedOn)T05:00:00+00:00","kg":80,"source":"manual","created_at":"\#(weighedOn)T05:00:00+00:00"}]"#)
    try insert(
      db, "exercises",
      json: #"[{"id":"bench","user_id":"\#(user)","name":"Bench Press","muscle_group":"Chest","equipment":"Barbell","is_dumbbell":false,"increment_kg":2.5,"created_at":"2026-08-01T00:00:00+00:00","rest_seconds":90},{"id":"squat","user_id":"\#(user)","name":"Squat (Barbell)","muscle_group":"Legs","equipment":"Barbell","is_dumbbell":false,"increment_kg":2.5,"created_at":"2026-08-01T00:00:00+00:00","rest_seconds":90}]"#)
  }
  return database
}

/// The same workout logged on the phone: Start 17:00, ✓ 17:30 and 17:50, Done 17:52.
private func phoneWorkout(_ database: LocalDatabase, exercise: String = "bench") throws {
  try database.writer.write { db in
    try insert(
      db, "workout_sessions",
      json: """
        [{"id":"s1","user_id":"\(user)","template_id":null,"performed_at":"\(at("15:00"))","started_at":"\(at("15:30"))",
          "finished_at":"\(at("15:52"))","created_at":"\(at("15:00"))","exercise_ids":null}]
        """)
    let ticks = ["15:30", "15:50"].enumerated().map { i, t in
      #"{"id":"x\#(i)","user_id":"\#(user)","session_id":"s1","exercise_id":"\#(exercise)","position":\#(i),"reps":8,"weight_kg":60,"is_warmup":false,"rir":2,"created_at":"\#(at("15:00"))","done_at":"\#(at(t))"}"#
    }
    try insert(db, "sets", json: "[\(ticks.joined(separator: ","))]")
  }
}

/// Started on the Watch at 17:00, applied on the phone as it arrives.
private func watchWorkout(_ database: LocalDatabase) throws {
  let snap = try database.watchGymSnapshot(now: date("15:00"))
  var w = WatchGym.start(id: "s1", template: nil, snapshot: snap, at: date("15:00"))
  w = WatchGym.addExercise(w, "bench", at: date("15:01"))
  for (i, t) in ["15:30", "15:50"].enumerated() {
    w = try #require(
      WatchGym.logSet(
        w, SetPlace(exerciseId: "bench", index: i), draft: SetDraft(kg: 60, reps: 8), hint: nil, showRir: false, at: date(t)))
  }
  w = WatchGym.finish(w, at: date("15:52"))
  #expect(try database.applyWatchWorkout(w, now: date("15:53")) == .applied)
}

private func gymDay(_ database: LocalDatabase) throws -> DayActivity {
  let h = try database.writer.read { try Readouts.health($0, fromDay: "2026-10-20", now: now) }
  return try #require(h.activity.first { $0.day == "2026-11-05" })
}

@Suite struct WatchCaloriesTests {
  /// Phone: the stretch is matched over 17:30–17:52 only (22 of 52 min),
  /// so it stays; Oura's ring minutes in the gym window (6.9) give way to
  /// the gym's 13.6: 500 − 6.9 + 13.6 = 506.7.
  @Test func aPhoneWorkoutKeepsTheStretch() throws {
    let database = try seeded()
    try phoneWorkout(database)
    let day = try gymDay(database)
    #expect(day.gym?.watchKcal == nil)
    #expect(day.gym?.kcal == 14)
    #expect(day.activeKcal == 507)
    let e = try #require(try database.writer.read { try Readouts.sessionEnergy($0, now: now) }["s1"])
    #expect(e.minutes == 20 && e.kcal == 14)
  }

  /// The only weigh-in is the day after (audit finding 6, answer 2a): the
  /// gym part uses it, as resting does: 80 × 0.085 × 2 = 13.6, so
  /// 500 − 6.9 + 13.6 = 506.7 as above (before: no gym part, 500).
  @Test func aWorkoutBeforeTheFirstWeighInUsesThatWeighIn() throws {
    let database = try seeded(weighedOn: "2026-11-06")
    try phoneWorkout(database)
    let day = try gymDay(database)
    #expect(day.gym?.kcal == 14)
    #expect(day.activeKcal == 507)
  }

  /// A squat whose exercise is stored as "Legs" (before the muscle split)
  /// resolves by its name to Quads, so its sets are leg sets: 80 × 0.17 × 2
  /// = 27.2, and 500 − 6.9 + 27.2 = 520.3.
  @Test func aSquatStoredAsLegsCountsAsLegSets() throws {
    let database = try seeded()
    try phoneWorkout(database, exercise: "squat")
    let day = try gymDay(database)
    #expect(day.gym?.kcal == 27)
    #expect(day.activeKcal == 520)
  }

  /// Watch: matched from Start, all 52 min inside, so the whole stretch
  /// goes: 1 MET × 52 min × 500/96 kcal = 270.8 out; 500 − 270.8 + 13.6 = 242.8.
  @Test func aWatchWorkoutIsMatchedFromStartAndTheStretchTakenOutWhole() throws {
    let database = try seeded()
    try watchWorkout(database)
    let day = try gymDay(database)
    #expect(day.gym?.watchKcal == 271)
    #expect(day.gym?.kcal == 14)
    #expect(day.activeKcal == 243)
    // The gym's own minutes stay 17:30–17:50.
    let e = try #require(try database.writer.read { try Readouts.sessionEnergy($0, now: now) }["s1"])
    #expect(e.minutes == 20 && e.kcal == 14)
  }

  /// The readouts re-read when a Watch workout's row changes (every table
  /// but the sync's own notes is watched, read from the schema).
  @Test func theReadoutsWatchTheWatchWorkoutsTable() throws {
    let database = try memoryDatabase()
    try database.writer.read { db in
      let data = try WatchedTables.data.databaseRegion(db)
      #expect(data.union(try Table("local_watch_workouts").databaseRegion(db)) == data)
    }
  }
}
