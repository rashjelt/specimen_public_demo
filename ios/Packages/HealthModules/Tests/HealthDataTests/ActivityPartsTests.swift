// A day Oura sent no activity for, or none at all, counts as the ring off
// all day (2026-11-21), and Food → Goal → Activity's parts add up to the
// day's activity through the whole reader (ring gaps, gym, night out).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let worn = String(repeating: "2", count: 288)

private func json(_ o: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) }

/// Oura from 1 Oct: 500 kcal a day, worn all day; 3 Nov sent only sleep,
/// 4 Nov nothing at all; on 6 Nov the ring was off 10:00–14:00 (half hours
/// 12–19 from 04:00). A 40-minute session on 5 Nov at 10:00.
private func seeded() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    var days: [[String: Any]] = []
    var d = "2026-10-01"
    while d <= "2026-11-07" {
      defer { d = FoodDay.addDays(d, 1) }
      if d == "2026-11-04" { continue }
      var row: [String: Any] = ["user_id": user, "day": d, "raw": [:], "synced_at": "\(d)T20:00:00+00:00"]
      if d != "2026-11-03" {
        var classes = Array(worn)
        if d == "2026-11-06" { for i in 12 * 6..<20 * 6 { classes[i] = "0" } }
        row["steps"] = 8000
        row["active_kcal"] = 500
        row["total_kcal"] = 2300
        row["class_5_min"] = String(classes)
        row["activity_halfhours"] = ["rest": Array(repeating: 1.0, count: 48), "active": Array(repeating: 1.0, count: 48)]
      } else {
        row["sleep_score"] = 70
      }
      days.append(row)
    }
    try insert(db, "oura_daily", json: json(days))
    try insert(
      db, "body_weights",
      json: #"[{"id":"w1","user_id":"\#(user)","measured_at":"2026-10-01T05:00:00+00:00","kg":80,"source":"manual","created_at":"2026-10-01T05:00:00+00:00"}]"#)
    try insert(
      db, "profile",
      json: """
        [{"user_id":"\(user)","sex":"male","birth_date":"1990-05-01","height_cm":180,"show_micros_missing":false,
          "rest_after_last_set":false,"today_am":true,"today_am_until":840,"today_pm":true,"today_pm_from":1080,
          "show_caffeine":true,"show_nicotine":true,"show_night_out":true,"supplement_daily":false,"alcohol_on_substances":false,"show_rir":true,"show_supplements":true,"show_photos":true,"show_blood_pressure":false,"caffeine_free_level":"normal","caffeine_half_life_source":"nights"}]
        """)
    try insert(
      db, "exercises",
      json: #"[{"id":"bench","user_id":"\#(user)","name":"Bench Press","muscle_group":"Chest","equipment":"Barbell","is_dumbbell":false,"increment_kg":2.5,"created_at":"2026-08-01T00:00:00+00:00","rest_seconds":90}]"#)
    try insert(
      db, "workout_sessions",
      json: #"[{"id":"s1","user_id":"\#(user)","template_id":null,"performed_at":"2026-11-05T08:00:00+00:00","created_at":"2026-11-05T08:00:00+00:00","exercise_ids":null}]"#)
    let ticks = ["08:05", "08:20", "08:40"].enumerated().map { i, t in
      #"{"id":"x\#(i)","user_id":"\#(user)","session_id":"s1","exercise_id":"bench","position":\#(i),"reps":8,"weight_kg":60,"is_warmup":false,"rir":2,"created_at":"2026-11-05T08:00:00+00:00","done_at":"2026-11-05T\#(t):00+00:00"}"#
    }
    try insert(db, "sets", json: "[\(ticks.joined(separator: ","))]")
    try insert(
      db, "nutrition_targets",
      json: #"[{"user_id":"\#(user)","daily_kcal":null,"weekly_kcal":null,"daily_protein_g":150,"deficit_kcal":300}]"#)
  }
  return database
}

private func activity(_ database: LocalDatabase) throws -> [String: DayActivity] {
  let h = try database.writer.read { try Readouts.health($0, fromDay: "2026-10-20", now: now) }
  return Dictionary(uniqueKeysWithValues: h.activity.map { ($0.day, $0) })
}

@Suite struct ActivityPartsTests {
  @Test func aDayWithoutActivityOrWithoutARowIsTheRingOffAllDay() throws {
    let byDay = try activity(try seeded())
    for d in ["2026-11-03", "2026-11-04"] {
      let a = try #require(byDay[d], "\(d) has no activity")
      let w = try #require(a.wear)
      #expect(a.deviceKcal == 0)
      #expect(w.wornMinutes == 0 && w.minutes == 1440 && w.tooShort)
      // Every half hour the usual: 500 kcal over 48 worn half hours.
      #expect(abs(w.filledKcal - 500) < 1e-6)
      #expect(a.activeKcal == w.filledKcal)
    }
    // Today, still running, isn't filled as off.
    #expect(byDay["2026-11-07"]?.wear?.filledKcal == 0)
  }

  @Test func theDevicesGapsGymAndNightAddUpToTheDaysActivity() throws {
    let byDay = try activity(try seeded())
    #expect(abs((byDay["2026-11-06"]?.wear?.filledKcal ?? 0) - 500 * 8 / 48) < 1e-6)
    let gymDay = try #require(byDay["2026-11-05"]?.gym)
    #expect(gymDay.sessions.map(\.id) == ["s1"])
    for a in byDay.values {
      let sum =
        (a.deviceKcal ?? 0) + (a.wear?.filledKcal ?? 0) - (a.gym?.replacedKcal ?? 0) + (a.gym?.kcal ?? 0) + a.nightKcal
      #expect(abs(sum - (a.activeKcal ?? 0)) < 1e-6, "\(a.day)")
    }
  }

  @Test func theNightOutsMoveIsKeptOnBothDays() {
    let a = DayActivity(day: "2026-11-05", source: .oura, steps: nil, activeKcal: 400, restingKcal: nil, asOf: nil, deviceKcal: 400)
    let b = DayActivity(day: "2026-11-06", source: .oura, steps: nil, activeKcal: 500, restingKcal: nil, asOf: nil, deviceKcal: 500)
    // Out until 06:00 on the 6th: 04:00–06:00 (4 half hours of 10) moves back.
    let out = ActivityMinutes.shiftNightActivity(
      [a, b], halfHours: ["2026-11-06": Array(repeating: 10, count: 48)],
      nights: [("2026-11-05", Timestamp.parse("2026-11-06T04:00:00+00:00")!.timeIntervalSince1970 * 1000)])
    #expect(out.map(\.nightKcal) == [40, -40])
    for x in out { #expect(x.deviceKcal! + x.nightKcal == x.activeKcal) }
    // No activity on the night's day: it gets the move alone, with a device count of 0.
    let alone = ActivityMinutes.shiftNightActivity(
      [b], halfHours: ["2026-11-06": Array(repeating: 10, count: 48)],
      nights: [("2026-11-05", Timestamp.parse("2026-11-06T04:00:00+00:00")!.timeIntervalSince1970 * 1000)])
    let night = alone.first { $0.day == "2026-11-05" }
    #expect(night?.deviceKcal == 0 && night?.nightKcal == 40 && night?.activeKcal == 40)
  }

  @Test func theRecentSessionsLineHasTheGymWindowAndTheGoalsCountedKcal() throws {
    let database = try seeded()
    let e = try database.writer.read { try Readouts.sessionEnergy($0, now: now) }
    let s1 = try #require(e["s1"])
    #expect(s1.minutes == 40)
    let home = try database.writer.read { try Readouts.foodHome($0, now: now) }
    let counted = try #require(home.goal.activity(on: "2026-11-05")?.gym?.sessions.first?.kcal)
    #expect(s1.kcal == counted && counted > 0)
  }

  @Test func theActivityPartsAddUpToTheGoalsActivityRow() throws {
    let home = try seeded().writer.read { try Readouts.foodHome($0, now: now) }
    let m = try #require(home.goal.maintenance)
    var checked = 0
    for a in home.goal.activity {
      guard let g = home.goal.dayGoal(a.day) else { continue }
      let row = Energy.goalRows(g, m).activity
      let parts = Energy.activityParts(a, goal: g, rowKcal: row)
      guard !parts.isEmpty else { continue }
      checked += 1
      #expect(parts.reduce(0) { $0 + $1.kcal } == row, "\(a.day)")
      // The rounding line is only the goal's own rounding to 10.
      if let r = parts.first(where: { $0.label == "Goal rounded to 10 kcal" }) { #expect(abs(r.kcal) <= 6, "\(a.day)") }
    }
    #expect(checked > 20)
    let ringOff = try #require(home.goal.activity(on: "2026-11-06"))
    let g = try #require(home.goal.dayGoal("2026-11-06"))
    let parts = Energy.activityParts(ringOff, goal: g, rowKcal: Energy.goalRows(g, m).activity)
    #expect(parts.first?.label == "Oura" && parts.first?.kcal == 500)
    #expect(parts.contains { $0.label == "Ring off 4 h, your usual activity" })
  }
}
