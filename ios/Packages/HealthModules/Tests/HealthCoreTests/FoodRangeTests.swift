// Food's Week and Month figures (audit step A, finding 9). Expected values
// worked by hand in docs/decisions.md 2026-12-06 "Audit fixes, wrong
// numbers step A".
import Foundation
import Testing

@testable import HealthCore

private func days(_ kcal: [String: Double]) -> [String: DaySummary] {
  Nutrition.summarizeDays(
    kcal.map { day, k in
      EntryLike(day: day, eatenAt: nil, items: [.init(grams: 100, per100: Per100(kcal: k, protein: 0, carbs: 0, fat: 0, fiber: nil))])
    })
}

@Suite struct FoodRangeTests {
  /// 2000 every day but 2300 on the 5th.
  let goal = { (day: String) -> Double? in day == "2026-11-05" ? 2300 : 2000 }

  @Test func theMonthSoFarAndItsDailyTarget() {
    let m = Nutrition.summarizeMonth([:], "2026-11-10", goal: goal)
    #expect(FoodRangeFigures.monthSoFar(m, today: "2026-11-10") == .init(elapsed: 10, goalSoFar: 20300))  // 9 × 2000 + 2300
    #expect(FoodRangeFigures.dailyTarget(m) == 2010)  // (29 × 2000 + 2300) / 30
    // A past month: every day has passed.
    #expect(FoodRangeFigures.monthSoFar(m, today: "2026-12-02") == .init(elapsed: 30, goalSoFar: 60300))

    // An elapsed day without a goal: no goal so far, no daily target.
    let gap = Nutrition.summarizeMonth([:], "2026-11-10") { $0 == "2026-11-03" ? nil : 2000 }
    #expect(FoodRangeFigures.monthSoFar(gap, today: "2026-11-10") == .init(elapsed: 10, goalSoFar: nil))
    #expect(FoodRangeFigures.dailyTarget(gap) == nil)
  }

  @Test func vsGoalAndTheGoalWithoutActivity() {
    let m = Nutrition.summarizeMonth(days(["2026-11-03": 2500]), "2026-11-10", goal: goal)
    #expect(FoodRangeFigures.vsGoal(m) == 490)  // 2500 per logged day − 2010
    #expect(FoodRangeFigures.goalWithoutActivity { $0 == "9999-12-31" ? 1800 : 2400 } == 1800)
  }

  @Test func earlierWeeksAndMonthsWithLogs() {
    // From 2026-11-10: the month and 5 before it (from 1 June) reach further
    // back than 9 weeks (14 Sep); 31 May is before both.
    #expect(FoodRangeFigures.comparedFrom("2026-11-10") == "2026-06-01")
    let d = days(["2026-11-03": 1900, "2026-10-01": 2100, "2026-05-31": 1800])
    let w = Nutrition.summarizeWeek(d, "2026-11-10", goal: goal)
    #expect(FoodRangeFigures.weeks(d, w, day: "2026-11-10", goal: goal).map(\.weekStart) == ["2026-11-09", "2026-11-02", "2026-09-28"])
    let m = Nutrition.summarizeMonth(d, "2026-11-10", goal: goal)
    #expect(FoodRangeFigures.months(d, m, day: "2026-11-10", goal: goal).map(\.from) == ["2026-11-01", "2026-10-01"])
  }
}
