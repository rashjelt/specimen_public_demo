// Step 6a: Today's readout from the local database (Oura nights with a low
// last night, logged sessions (recorded strength workouts don't count) for the gym
// streak, meals and a Fasted answer for the food streak, yesterday's dinner
// before bed, a 0–50 kcal day to ask about).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// Sun 8.11.2026 12:00 Helsinki.
private let now = Timestamp.parse("2026-11-08T10:00:00Z")!

private func entry(_ id: String, day: String, at: String, kcal: Double, protein: Double) -> (String, String) {
  (
    #"{"id":"\#(id)","user_id":"\#(user)","day":"\#(day)","name":"Meal","eaten_at":"\#(at)","created_at":"\#(at)"}"#,
    #"""
    {"id":"\#(id)i","user_id":"\#(user)","entry_id":"\#(id)","position":0,"name":"Food","grams":100,"kcal_100g":\#(kcal),
     "protein_100g":\#(protein),"carbs_100g":0,"fat_100g":0,"unit":"g","micros_100":{}}
    """#
  )
}

private func todayData() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    // 20 Oura nights at HRV 50; last night 40 (−20 % vs the 14 before).
    let days = (0..<20).map { FoodDay.addDays("2026-11-08", -19 + $0) }
    let rows = days.map { day in
      #"""
      {"user_id":"\#(user)","day":"\#(day)","hrv_avg":\#(day == "2026-11-08" ? 40 : 50),"lowest_hr":50,"total_sleep_s":25000,
      "sleep_score":80,"readiness_score":75,"latency_s":600,"bedtime_start":"\#(FoodDay.addDays(day, -1))T21:00:00+00:00",
      "bedtime_end":"\#(day)T05:00:00+00:00","raw":{},"synced_at":"\#(day)T06:00:00+00:00"}
      """#
    }
    try insert(db, "oura_daily", json: "[\(rows.joined(separator: ","))]")
    // Logged sessions: two this week, two last week; the week before has two recorded strength workouts.
    let sessions = ["2026-11-02T06:00:00+00:00", "2026-11-04T06:00:00+00:00", "2026-10-27T06:00:00+00:00", "2026-10-29T06:00:00+00:00"]
    try insert(
      db, "workout_sessions",
      json: "[" + sessions.enumerated().map { i, at in
        #"{"id":"s\#(i)","user_id":"\#(user)","performed_at":"\#(at)","created_at":"\#(at)"}"#
      }.joined(separator: ",") + "]")
    try insert(
      db, "workouts",
      json: #"""
        [{"id":"w1","user_id":"\#(user)","source":"apple_health","kind":"strength","activity":"Strength","started_at":"2026-10-20T15:00:00+00:00","duration_s":3000,"created_at":"2026-10-20T16:00:00+00:00"},
         {"id":"w2","user_id":"\#(user)","source":"oura","kind":"strength","activity":"Strength","started_at":"2026-10-20T15:05:00+00:00","duration_s":3000,"created_at":"2026-10-20T16:00:00+00:00"},
         {"id":"w3","user_id":"\#(user)","source":"oura","kind":"strength","activity":"Strength","started_at":"2026-10-22T15:00:00+00:00","duration_s":3000,"created_at":"2026-10-22T16:00:00+00:00"}]
        """#)
    // Meals on 6.11. and 7.11. (dinner 19:00 Helsinki, bed 23:00), today 30 kcal so far; 5.11. fasted; 4.11. a meal.
    let e = [
      entry("e1", day: "2026-11-04", at: "2026-11-04T10:00:00+00:00", kcal: 500, protein: 30),
      entry("e2", day: "2026-11-06", at: "2026-11-06T10:00:00+00:00", kcal: 600, protein: 40),
      entry("e3", day: "2026-11-07", at: "2026-11-07T10:00:00+00:00", kcal: 700, protein: 50),
      entry("e4", day: "2026-11-07", at: "2026-11-07T17:00:00+00:00", kcal: 800, protein: 60),
      entry("e5", day: "2026-11-08", at: "2026-11-08T08:00:00+00:00", kcal: 30, protein: 2),
    ]
    try insert(db, "food_entries", json: "[\(e.map(\.0).joined(separator: ","))]")
    try insert(db, "food_entry_items", json: "[\(e.map(\.1).joined(separator: ","))]")
    try insert(db, "food_day_marks", json: #"[{"user_id":"\#(user)","day":"2026-11-05","status":"fasted"}]"#)
    try insert(
      db, "nutrition_targets",
      json: #"[{"user_id":"\#(user)","daily_kcal":2500,"daily_protein_g":150,"deficit_kcal":300,"created_at":"2026-10-01T00:00:00+00:00"}]"#)
    try insert(
      db, "body_weights",
      json: #"[{"id":"w1","user_id":"\#(user)","measured_at":"2026-11-01T05:00:00+00:00","kg":80,"source":"manual","created_at":"2026-11-01T05:00:00+00:00"}]"#
    )
  }
  return database
}

@Suite struct TodayReadoutTests {
  @Test func todaysCards() throws {
    let database = try todayData()
    let t = try database.writer.read { try Readouts.todayHome($0, now: now) }
    #expect(t.day == "2026-11-08" && t.foodDay == "2026-11-08")
    #expect(t.totals.kcal == 30 && t.totals.protein == 2)
    #expect(t.proteinTarget == 150)
    #expect(t.proteinPerKg == 2.0 / 80)
    #expect(!t.profileComplete)
    // Gym: 2 this week; this week and last week. The week of the two
    // recorded workouts doesn't count (Apple Health plan 21: logged only).
    let gym = t.gym(frequency: Today.gymGoal)
    #expect(gym.streak == 2 && gym.thisWeek == 2 && gym.thisWeekMet)
    // A frequency of 1 keeps the streak with 1 session a week.
    #expect(Today.gymStreakMin(frequency: 1) == 1 && Today.gymStreakMin(frequency: 14) == Today.gymStreakMin)
    #expect(!t.trainedToday)
    // Food: 6.11.–7.11. logged, 5.11. fasted, 4.11. logged; today has 30 kcal of a meal.
    #expect(t.loggedToday)
    #expect(t.foodStreak == 5)
    #expect(t.fastingKcal == nil)
    let night = try #require(t.lastNight)
    #expect(night.night.day == "2026-11-08" && night.night.hrv == 40)
    #expect(night.hrvPct == -20)
    // Yesterday's dinner at 17:00 UTC, bed at 21:00 UTC.
    #expect(night.mealToBedMin == 240)
    #expect(t.missingNight == Today.missingNightText(oura: true))
    #expect(t.week.range.totalKcal == 30 + 1500 + 600 + 500)
  }

  @Test func yesterdaysNearlyEmptyDayIsAsked() throws {
    let database = try todayData()
    let t = try database.writer.read { try Readouts.todayHome($0, now: Timestamp.parse("2026-11-06T08:00:00Z")!) }
    // 5.11. has no entries but a Fasted answer: no question. 6.11. morning: yesterday is 5.11.
    #expect(t.fastingKcal == nil)
    // 8.11. has a meal (30 kcal): never asked.
    let after = try database.writer.read { try Readouts.todayHome($0, now: Timestamp.parse("2026-11-09T08:00:00Z")!) }
    #expect(after.fastingKcal == nil)
    // 2.11. has nothing logged and no answer: asked on 3.11.
    let empty = try database.writer.read { try Readouts.todayHome($0, now: Timestamp.parse("2026-11-03T08:00:00Z")!) }
    #expect(empty.fastingKcal == 0)
  }

  // Step 6b.

  @Test func mondaysReviewAndTheListTimes() throws {
    let database = try todayData()
    let sunday = try database.writer.read { try Readouts.todayHome($0, now: now) }
    #expect(sunday.review == nil)
    // No profile row: AM until 14:00, PM from 18:00.
    #expect(sunday.amUntil == 840 && sunday.pmFrom == 1080)
    let monday = try database.writer.read { try Readouts.todayHome($0, now: Timestamp.parse("2026-11-09T08:00:00Z")!) }
    let r = try #require(monday.review)
    #expect(r.from == "2026-11-02" && r.to == "2026-11-08" && r.week == 45)
    // No photo settings: weekly on Monday (the default), and no photos that week.
    #expect(r.gym == 2 && r.hrvSource == .oura && r.photos == false)
    #expect(r.proteinTarget == 150 && r.alcohol?.days == 0)
    // Nights waking 3.–9.11. (the data ends on 8.11.): HRV 50 except 8.11.'s 40.
    #expect(abs(r.avgHrv! - (50 * 5 + 40) / 6.0) < 1e-9)
  }

  @Test func theMorningAfterANightOut() throws {
    let database = try todayData()
    // A night out on 7.11. from 20:00 Helsinki; Oura's sleep began 23:10 (bed 21:00Z + 10 min).
    try database.writer.write { db in
      try insert(
        db, "nights",
        json: #"""
          [{"id":"n1","user_id":"\#(user)","day":"2026-11-07","started_at":"2026-11-07T18:00:00+00:00","no_sleep":false,
            "created_at":"2026-11-07T18:00:00+00:00"}]
          """#)
    }
    let t = try database.writer.read { try Readouts.todayHome($0, now: now) }
    let end = try #require(t.nightEnd)
    #expect(end.id == "n1" && end.source == "sleep" && !end.noSleepFound)
    #expect(Timestamp.parse(end.endAt) == Timestamp.parse("2026-11-07T21:10:00Z"))
    let morning = try #require(t.morning)
    #expect(morning.day == "2026-11-07")
    // HRV vs the night's own normal (the 14 nights before at 50).
    #expect(abs(try #require(t.lastNight?.hrvPct) - -20) < 1e-9)

    try database.confirmNight(id: "n1", action: "ok", now: now)
    let confirmed = try database.writer.read { try Row.fetchOne($0, sql: "SELECT confirmed_at, no_sleep FROM nights WHERE id = 'n1'")! }
    #expect(confirmed["confirmed_at"] as String == "2026-11-08T10:00:00.000Z" && !(confirmed["no_sleep"] as Bool))
    #expect(try database.writer.read { try Readouts.todayHome($0, now: now) }.nightEnd == nil)
  }

  @Test func changingTheEndSettlesTheNightFirst() throws {
    let database = try todayData()
    try database.writer.write { db in
      try insert(
        db, "nights",
        json: #"""
          [{"id":"n1","user_id":"\#(user)","day":"2026-11-07","started_at":"2026-11-07T18:00:00+00:00","no_sleep":false,
            "created_at":"2026-11-07T18:00:00+00:00"}]
          """#)
    }
    try database.confirmNight(id: "n1", action: "no_sleep", endAt: "2026-11-08T01:30:00.000Z", now: now)
    let row = try database.writer.read { try Row.fetchOne($0, sql: "SELECT end_at, end_source, no_sleep, confirmed_at FROM nights WHERE id = 'n1'")! }
    #expect(row["end_at"] as String == "2026-11-08T01:30:00.000Z" && row["end_source"] as String == "manual")
    #expect(row["no_sleep"] as Bool && row["confirmed_at"] as String? != nil)
    // Before the night's start: refused.
    #expect(throws: InputError.self) {
      try database.confirmNight(id: "n1", action: "time", endAt: "not a time", now: now)
    }
  }
}
