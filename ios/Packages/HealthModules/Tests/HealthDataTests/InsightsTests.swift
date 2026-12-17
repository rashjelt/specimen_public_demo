// Step 7a: Insights' readout from the local database (Last week review,
// Maintenance calories and deficit presets, Protein per meal over 14 days,
// Fiber and micronutrients vs NNR 2023 over the last 7 complete food days,
// Deload check, Sleep regularity + approximate SRI + 28-night chart, and
// Eating before bed).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// Sun 8.11.2026 12:00 Helsinki.
private let now = Timestamp.parse("2026-11-08T10:00:00Z")!

private func mealEntry(
  _ id: String, day: String, at: String, kcal: Double, protein: Double, fiber: Double = 6, vitD: Double = 2
) -> (String, String) {
  (
    #"{"id":"\#(id)","user_id":"\#(user)","day":"\#(day)","name":"Meal","eaten_at":"\#(at)","created_at":"\#(at)"}"#,
    #"""
    {"id":"\#(id)i","user_id":"\#(user)","entry_id":"\#(id)","position":0,"name":"Food","grams":200,"kcal_100g":\#(kcal / 2),
     "protein_100g":\#(protein / 2),"carbs_100g":25,"fat_100g":8,"fiber_100g":\#(fiber / 2),"unit":"g",
     "micros_100":[{"key":"vitamin_d","name":"Vitamin D","amount":\#(vitD / 2),"unit":"µg"}]}
    """#
  )
}

private func insightsDatabase() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    try insert(
      db, "profile",
      json: #"""
        [{"user_id":"\#(user)","sex":"male","height_cm":180,"birth_date":"1995-05-01","accent_color":"#e11d48",
          "show_caffeine":true,"show_nicotine":true,"show_night_out":true,"supplement_daily":false,"alcohol_on_substances":false,"show_rir":true,"show_supplements":true,"show_photos":true,"show_blood_pressure":false,"caffeine_free_level":"normal","caffeine_half_life_source":"nights",
          "show_micros_missing":false,"rest_after_last_set":false,"today_am":true,"today_am_until":840,"today_pm":true,"today_pm_from":1080,
          "created_at":"2026-01-01T00:00:00+00:00"}]
        """#)
    try insert(
      db, "nutrition_targets",
      json: #"[{"user_id":"\#(user)","daily_kcal":null,"daily_protein_g":150,"deficit_kcal":300,"created_at":"2026-10-01T00:00:00+00:00"}]"#)

    // 30 weigh-ins at 80 kg across the window.
    let weights = (0..<30).map { i -> String in
      let d = FoodDay.addDays("2026-11-08", -29 + i)
      return #"{"id":"w\#(i)","user_id":"\#(user)","measured_at":"\#(d)T05:00:00+00:00","kg":80,"source":"manual","created_at":"\#(d)T05:00:00+00:00"}"#
    }
    try insert(db, "body_weights", json: "[\(weights.joined(separator: ","))]")

    // 25 Oura nights with steady bedtime 21:00Z → 05:00Z, active_kcal 500, total_kcal 2400.
    let oura = (0..<25).map { i -> String in
      let d = FoodDay.addDays("2026-11-08", -24 + i)
      let prev = FoodDay.addDays(d, -1)
      let score = 75 + (i % 10)
      let hrv = 45 + (i % 8)
      return #"""
      {"user_id":"\#(user)","day":"\#(d)","hrv_avg":\#(hrv),"lowest_hr":50,"total_sleep_s":27000,
       "sleep_score":\#(score),"readiness_score":80,"latency_s":600,"bedtime_start":"\#(prev)T21:00:00+00:00",
       "bedtime_end":"\#(d)T05:00:00+00:00","steps":9000,"active_kcal":500,"total_kcal":2400,
       "raw":{},"synced_at":"\#(d)T06:00:00+00:00"}
      """#
    }
    try insert(db, "oura_daily", json: "[\(oura.joined(separator: ","))]")

    // 22 logged food days ending yesterday (2026-11-07), two meals/day (protein 40 g and 25 g; threshold at 80 kg is 32 g → 1/2 adequate).
    var entries: [String] = []
    var items: [String] = []
    for i in 1...22 {
      let d = FoodDay.addDays("2026-11-08", -i)
      let m1 = mealEntry("m1_\(i)", day: d, at: "\(d)T10:00:00+00:00", kcal: 1100, protein: 40)
      let gapHours = 16 + (i % 4)
      let m2 = mealEntry("m2_\(i)", day: d, at: String(format: "%@T%02d:00:00+00:00", d, gapHours), kcal: 1100, protein: 25)
      entries.append(m1.0)
      entries.append(m2.0)
      items.append(m1.1)
      items.append(m2.1)
    }
    try insert(db, "food_entries", json: "[\(entries.joined(separator: ","))]")
    try insert(db, "food_entry_items", json: "[\(items.joined(separator: ","))]")

    // A Vitamin D supplement on 2026-11-06 (25 µg).
    try insert(
      db, "intake_entries",
      json: #"""
        [{"id":"ie1","user_id":"\#(user)","substance":"supplement","name":"Vitamin D","unit":"tablet","dose":1,
          "content":[{"key":"vitamin_d","name":"Vitamin D","amount":25,"unit":"µg"}],
          "strength":25,"strength_unit":"µg","taken_at":"2026-11-06T08:00:00+00:00","created_at":"2026-11-06T08:00:00+00:00"}]
        """#)
  }
  return database
}

@Suite struct InsightsReadoutTests {
  @Test func assemblesAllSevenStep7aSubjects() throws {
    let database = try insightsDatabase()
    let ins = try database.writer.read { try Readouts.insightsHome($0, now: now) }

    #expect(ins.today == "2026-11-08" && ins.foodToday == "2026-11-08")
    #expect(ins.trendKg == 80)
    #expect(ins.ouraConnected)

    // 1. Last week review (27.10.–2.11. when today is Sun 8.11.).
    #expect(ins.review.from == "2026-10-26" && ins.review.to == "2026-11-01")
    #expect(ins.review.daysLogged == 7 && ins.review.avgKcal == 2200)

    // 2. Maintenance & targets.
    let maint = try #require(ins.maintenance)
    #expect(maint.resting.from == "profile")
    let tdee = try #require(ins.tdee.estimate)
    #expect(tdee.loggedDays == 22 && abs(tdee.avgIntake - 2200) < 1e-9)

    // 3. Protein per meal (80 kg → 32 g threshold; 1 of 2 meals adequate on logged days).
    let prot = try #require(ins.protein)
    #expect(prot.thresholdG == 32 && prot.days.count == 14)
    #expect(prot.avgAdequate == 1)
    #expect(prot.days.last?.day == "2026-11-08" && prot.days.last?.meals == 0)

    // 4. Fiber and micronutrients vs NNR 2023 (7 complete food days, with Vitamin D supplement).
    let nutrients = try database.writer.read { try Readouts.nutrientIntake($0, days: 7, now: now) }
    guard case .ok(let nDays, let avgKcal, let gaps, let withSupps) = nutrients else {
      Issue.record("Expected nutrients .ok, got \(nutrients)")
      return
    }
    #expect(nDays == 7 && avgKcal == 2200 && withSupps)
    let vitD = try #require(gaps.first { $0.key == "vitamin_d" })
    // 4 µg/day from meals + 25/7 µg/day from the supplement on 6.11.
    #expect(abs(vitD.avg - (4 + 25.0 / 7.0)) < 1e-9)
    // A month: 22 of its 30 days have food, and the average is over those 22 only.
    let month = try database.writer.read { try Readouts.nutrientIntake($0, days: 30, now: now) }
    guard case .ok(let monthDays, let monthKcal, let monthGaps, _) = month else {
      Issue.record("Expected a month's nutrients .ok, got \(month)")
      return
    }
    #expect(monthDays == 22 && monthKcal == 2200)
    let monthD = try #require(monthGaps.first { $0.key == "vitamin_d" })
    #expect(abs(monthD.avg - (4 + 25.0 / 22.0)) < 1e-9)
    #expect(NutrientGaps.periodText(182) == "6 months" && NutrientGaps.periodText(7) == "7 days")
    // 2 weeks is no longer offered (2026-11-16): a stored 14 reads as 7 days.
    #expect(NutrientGaps.period(14) == 7 && NutrientGaps.period(30) == 30)

    // 5. Deload check.
    #expect(ins.deload.level == .none)

    // 6. Sleep regularity (14 nights in window, steady 23:00 → 07:00 Helsinki).
    let reg = try #require(ins.regularity.result)
    #expect(reg.nights == 14 && reg.band == .le30 && reg.lateNights.isEmpty)
    #expect(ins.regularity.chart.count == 25)
  }

  /// Eating before bed (2026-11-12): the nights start at the first
  /// timed meal, each with its meal gap; 2 h on 5 of the 22 days (late), 3–5 h on 17.
  @Test func lastMealToBedNights() throws {
    let database = try insightsDatabase()
    try database.saveTargets(TargetsInput(dailyKcal: nil, dailyProteinG: 60, deficitKcal: 300), now: now)
    let dose = try database.writer.read { try Readouts.doseData($0, now: now) }

    let timed = dose.nights.filter { $0.mealGapMin != nil }
    #expect(dose.nights.first?.day == "2026-10-17" && timed.count == 22)
    #expect(timed.filter { MealTiming.isLate($0.mealGapMin!) }.count == 5)
    // 7.11. (i = 1): last meal 17:00Z, in bed 21:00Z.
    #expect(dose.nights.first { $0.day == "2026-11-07" }?.mealGapMin == 240)
    #expect(dose.proteinTargetG == 60 && dose.proteinByDay["2026-11-07"] == 65)

    let r = MealTiming.response(dose.nights, .hrv, .phone(.normal))
    #expect(r.leftOut == 0 && r.late + r.early == r.nights && r.nights > 0)
    #expect(MealTiming.protein(dose.nights, proteinByDay: dose.proteinByDay, targetG: dose.proteinTargetG)
      == MealProtein(earlyMet: 17, early: 17, lateMet: 5, late: 5))
  }

  /// Sleep regularity from sleep onset, late nights from 3 h (audit science
  /// sleep plan step C; hand values in decisions.md 2026-12-08 step C).
  /// 14 nights to 8.11., UTC, waking at 07:00; the last 3 fall asleep `late`.
  private func regularityNights(late: String, bed: String = "23:00", latencyS: Double = 0) -> [Night] {
    (0..<14).map { i in
      let day = FoodDay.addDays("2026-11-08", -13 + i)
      let start = i >= 11 ? "\(day)T\(late):00Z" : "\(FoodDay.addDays(day, -1))T\(bed):00Z"
      return Night.oura(
        day: day, bedtimeStart: start, bedtimeEnd: "\(day)T07:00:00Z", latencyS: latencyS, totalSleepS: 25_000, hrv: 50,
        sleepScore: nil, readiness: nil, lowestHr: nil, avgHr: nil, efficiency: nil, deepS: nil, remS: nil)
    }
  }

  @Test func sleepRegularityFromOnset() throws {
    let utc = TimeZone(identifier: "UTC")!
    // 11 at 23:00 (−60), 3 at 02:00 (+120): exactly 3 h off, counted.
    // Mean −300/14 = −21.43; SD √(76371.43 / 13) = 76.65 → 61–90.
    let counted = try #require(SleepRegularity.compute(regularityNights(late: "02:00"), today: "2026-11-08", timeZone: utc))
    #expect(counted.lateNights.isEmpty && !counted.lateNightsFrequent)
    #expect(abs(counted.onsetSd - 76.6467) < 0.001 && counted.band == .b61_90)
    #expect(abs(counted.avgOnset - -300.0 / 14) < 1e-9 && counted.wakeSd == 0)

    // At 02:30 (+150, 3.5 h off): 3 of 14 ≤ 1 in 4, left out; SD 0, ≤ 30.
    let left = try #require(SleepRegularity.compute(regularityNights(late: "02:30"), today: "2026-11-08", timeZone: utc))
    #expect(left.lateNights.map(\.day) == ["2026-11-06", "2026-11-07", "2026-11-08"] && !left.lateNightsFrequent)
    #expect(left.lateNights.map(\.onset) == ["2026-11-06T02:30:00.000Z", "2026-11-07T02:30:00.000Z", "2026-11-08T02:30:00.000Z"])
    #expect(left.onsetSd == 0 && left.band == .le30 && left.avgOnset == -60 && left.onsetSdAll > 0)

    // In bed 22:45 and 01:45 with 15 min to fall asleep: onset 23:00 and
    // 02:00, as the first case; the bedtime mean (−75 × 11 + 105 × 3) / 14
    // = −510/14 = −36.43 is still As needed's usual bedtime.
    let latency = try #require(
      SleepRegularity.compute(
        regularityNights(late: "01:45", bed: "22:45", latencyS: 900), today: "2026-11-08", timeZone: utc))
    #expect(latency.lateNights.isEmpty && abs(latency.onsetSd - 76.6467) < 0.001 && latency.band == .b61_90)
    #expect(abs(latency.avgOnset - -300.0 / 14) < 1e-9 && abs(latency.avgBed - -510.0 / 14) < 1e-9)
  }

  @Test func savingDeficitUpdatesTargets() throws {
    let database = try insightsDatabase()
    try database.saveTargets(TargetsInput(dailyKcal: nil, dailyProteinG: 150, deficitKcal: 550), now: now)
    let ins = try database.writer.read { try Readouts.insightsHome($0, now: now) }
    #expect(ins.targets.deficitKcal == 550 && ins.targets.dailyKcal == nil)
  }
}
