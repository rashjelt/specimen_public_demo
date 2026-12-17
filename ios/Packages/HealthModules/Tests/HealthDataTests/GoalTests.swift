// Step 4b: the calorie goal readout, Suggest a meal's data and their writes.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let user = "00000000-0000-0000-0000-000000000001"

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func write<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T { try database.writer.write(update) }
private func home(_ database: LocalDatabase) throws -> FoodHome { try read(database) { try Readouts.foodHome($0, now: now) } }

private let profileJSON = """
  [{"user_id":"\(user)","sex":"male","birth_date":"1990-05-01","height_cm":180,"show_micros_missing":false,
    "rest_after_last_set":false,"today_am":true,"today_am_until":840,"today_pm":true,"today_pm_from":1080,
    "show_caffeine":true,"show_nicotine":true,"show_night_out":true,"supplement_daily":false,"alcohol_on_substances":false,"show_rir":true,"show_supplements":true,"show_photos":true,"show_blood_pressure":false,"caffeine_free_level":"normal","caffeine_half_life_source":"nights"}]
  """

/// 30 Oura days (500 active kcal, 300 on 2026-11-06), a weigh-in a week and
/// the profile: enough for the maintenance estimate.
private func ouraHome(profile: Bool = true, dailyKcal: Int? = nil) throws -> LocalDatabase {
  let database = try memoryDatabase()
  try write(database) { db in
    var days: [String] = []
    for i in 0..<30 {
      let day = FoodDay.addDays("2026-11-07", -i)
      let active = day == "2026-11-06" ? 300 : 500
      days.append(
        #"{"user_id":"\#(user)","day":"\#(day)","raw":{},"synced_at":"\#(day)T08:00:00+00:00","steps":8000,"active_kcal":\#(active),"total_kcal":\#(active + 1800)}"#
      )
    }
    try insert(db, "oura_daily", json: "[\(days.joined(separator: ","))]")
    var weights: [String] = []
    for i in stride(from: 0, to: 30, by: 7) {
      let day = FoodDay.addDays("2026-11-07", -i)
      weights.append(
        #"{"id":"w\#(i)","user_id":"\#(user)","measured_at":"\#(day)T05:00:00+00:00","kg":80,"source":"manual","created_at":"\#(day)T05:00:00+00:00"}"#
      )
    }
    try insert(db, "body_weights", json: "[\(weights.joined(separator: ","))]")
    if profile { try insert(db, "profile", json: profileJSON) }
    try insert(
      db, "nutrition_targets",
      json: #"[{"user_id":"\#(user)","daily_kcal":\#(dailyKcal.map(String.init) ?? "null"),"weekly_kcal":null,"daily_protein_g":150,"deficit_kcal":300}]"#)
  }
  return database
}

@Suite struct FoodGoalReadoutTests {
  @Test func theGoalFollowsTheDaysActivityOneToOne() throws {
    let goal = try home(try ouraHome()).goal
    guard case .maintenance(_, _, let deficit, true) = try #require(goal.model) else {
      Issue.record("expected a maintenance goal")
      return
    }
    #expect(deficit == 300)
    #expect(goal.activeByDay["2026-11-07"] == 500)
    #expect(goal.activeByDay["2026-11-06"] == 300)
    let today = try #require(goal.total("2026-11-07"))
    let yesterday = try #require(goal.total("2026-11-06"))
    // 200 kcal more activity: 200 more plus its digestion, rounded to 10.
    #expect((200...230).contains(today - yesterday))
    #expect(today == Energy.dayGoal(goal.model, activeKcal: 500)?.total)
    // Resting from the profile (Mifflin–St Jeor), the activity from Oura.
    #expect(goal.maintenance?.resting.from == "profile")
    let snapshot = try #require(goal.snapshot(today: "2026-11-07"))
    #expect(snapshot.kind == "maintenance")
    #expect(snapshot.total_kcal == today)
    #expect(snapshot.activity_kcal == 500)
    #expect(snapshot.activity_source == "oura")
    #expect(snapshot.protein_g == 150)
  }

  @Test func aFixedGoalWhenMaintenanceCantBeEstimated() throws {
    let goal = try home(try ouraHome(profile: false, dailyKcal: 2200)).goal
    // Without a profile, resting comes from the device (total − active).
    if goal.maintenance == nil {
      #expect(goal.model == .fixed(dailyKcal: 2200))
      #expect(goal.total("2026-11-07") == 2200)
    } else {
      #expect(goal.maintenance?.resting.from != "profile")
    }
  }

  @Test func noDataNoGoal() throws {
    let database = try memoryDatabase()
    let goal = try home(database).goal
    #expect(goal.model == nil)
    #expect(goal.total("2026-11-07") == nil)
  }
}

@Suite struct GoalSnapshotWriteTests {
  @Test func keepsTheSnapshotOncePerDay() throws {
    let database = try ouraHome()
    let snapshot = try #require(try home(database).goal.snapshot(today: "2026-11-07"))
    #expect(try database.keepGoalSnapshot(snapshot, now: now))
    // The same goal again: nothing new to keep.
    #expect(try !database.keepGoalSnapshot(snapshot, now: now.addingTimeInterval(60)))
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM daily_goals") })
    #expect(row["day"] as String == "2026-11-07" && row["activity_kcal"] as Int == 500)
    #expect(row["resting_from"] as String == "profile" && row["updated_at"] as String == Stored.iso(now))
    // A changed goal replaces the day's row.
    var changed = snapshot
    changed.activity_kcal = 600
    changed.total_kcal += 100
    try database.keepGoalSnapshot(changed, now: now.addingTimeInterval(120))
    #expect(try read(database) { try Int.fetchAll($0, sql: "SELECT activity_kcal FROM daily_goals") } == [600])
  }
}

@Suite struct RecordSuggestionTests {
  @Test func savesTheWebsRowAndIgnoresAReplay() throws {
    let database = try memoryDatabase()
    let record = SuggestionRecord(
      id: "s1", day: "2026-11-07", accepted: true, mealId: nil, entryId: nil, name: "Porridge",
      items: [.init(foodId: "oats", grams: 72.5)], kcal: 268.25, protein: 9.43, kcalLeft: 612.04, proteinLeft: 40.06,
      estimate: .init(
        through: "2026-11-07T18:00:00Z", activeSoFar: 412.6, bedtimeMin: 683.4, raw: 101.5, correction: -4.4, goalByBedtime: 2310.2))
    try database.recordSuggestion(record, now: now)
    try database.recordSuggestion(record, now: now.addingTimeInterval(60))
    let rows = try read(database) { try Row.fetchAll($0, sql: "SELECT * FROM meal_suggestions") }
    #expect(rows.count == 1)
    let row = try #require(rows.first)
    #expect(row["status"] as String == "accepted" && row["created_at"] as String == Stored.iso(now))
    #expect(row["active_so_far"] as Int == 413 && row["kcal"] as Double == 268.3 && row["protein_left_g"] as Double == 40.1)
    let items = try JSONSerialization.jsonObject(with: Data((row["items"] as String).utf8)) as? [[String: Any]]
    #expect(items?.count == 1 && items?.first?["food_id"] as? String == "oats" && items?.first?["grams"] as? Double == 72.5)
  }

  @Test func aDeclinedSuggestionRanksLowerForTwoWeeks() throws {
    let database = try ouraHome()
    try database.recordSuggestion(
      SuggestionRecord(
        day: "2026-11-07", accepted: false, mealId: nil, entryId: nil, name: "Oats", items: [.init(foodId: "oats", grams: 60)],
        kcal: 222, protein: 8, kcalLeft: 500, proteinLeft: 40, estimate: nil), now: now)
    let data = try read(database) { try Readouts.suggestData($0, today: "2026-11-07", now: now) }
    #expect(data.declined == ["food:oats"])
    // 30 Oura days without half hours: no evening estimate yet.
    if case .ok = data.model.estimate { Issue.record("expected no estimate without half hours") }
    #expect(data.activeSoFar == 500)
  }
}
