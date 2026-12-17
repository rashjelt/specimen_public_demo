// A meal's minutes on its own food day (audit step A, finding 2): a night
// out's 05:00 meal is the day's last, not its first. Expected values worked
// by hand in docs/decisions.md 2026-12-06 "Audit fixes, wrong numbers step A".
import Foundation
import Testing

@testable import HealthCore

@Suite struct FoodDayMinutesTests {
  // Food day 2026-03-14, Helsinki at UTC+2 (summer time starts 29 Mar).
  let day = "2026-03-14"
  let dinner = "2026-03-14T16:00:00Z"  // 18:00 local
  let lateMeal = "2026-03-15T03:00:00Z"  // 05:00 local the next morning, a night out

  @Test func minutesCountFromTheFoodDaysMidnight() {
    #expect(FoodDay.foodDayMinutes(dinner, day: day) == 1080)
    #expect(FoodDay.foodDayMinutes(lateMeal, day: day) == 1740)  // 1440 + 300
    #expect(FoodDay.foodDayMinutes("2026-03-14T05:30:00Z", day: day) == 450)  // 07:30
    #expect(FoodDay.foodDayMinutes("2026-03-14T23:00:00Z", day: day) == 1500)  // 01:00 the next night
    // The clock-only version, kept for "now" and Oura, reads the late meal as the morning's 05:00.
    #expect(FoodDay.foodDayMinutes(lateMeal) == 300)
  }

  @Test func windowAndLastMealRunPastFour() {
    let w = Nutrition.eatingWindow([dinner, nil, lateMeal], day: day)
    #expect(w == EatingWindow(firstMin: 1080, lastMin: 1740, windowMin: 660))  // before: 300–1080, 780
    #expect(Nutrition.lastMealAt([lateMeal, dinner], day: day) == lateMeal)  // before: the 18:00 one
    let item = EntryLike.Item(grams: 100, per100: Per100(kcal: 100, protein: 0, carbs: 0, fat: 0, fiber: nil))
    let days = Nutrition.summarizeDays([
      EntryLike(day: day, eatenAt: dinner, items: [item]), EntryLike(day: day, eatenAt: lateMeal, items: [item]),
    ])
    #expect(days[day]?.window == EatingWindow(firstMin: 1080, lastMin: 1740, windowMin: 660))
  }
}
