// The food day's start and the latest meal time, read from
// FoodDay.rolloverHours (one-constant plan step 1). Expected values worked by
// hand in docs/decisions.md "The audit's one-constant findings: built", step 1:
// Helsinki is UTC+2 in winter and UTC+3 in summer; the clocks go 03:00 → 04:00
// on 29 Mar 2026 and 04:00 → 03:00 on 25 Oct 2026.
import Foundation
import Testing

@testable import HealthCore

@Suite struct FoodDayStartTests {
  func ms(_ iso: String) -> Double { parseMs(iso)! }

  @Test func aDayStartsAtFourLocal() {
    #expect(FoodDay.startMs("2026-03-14") == ms("2026-03-14T02:00:00Z"))
    #expect(FoodDay.startMs("2026-03-29") == ms("2026-03-29T01:00:00Z"))
    #expect(FoodDay.startMs("2026-10-25") == ms("2026-10-25T02:00:00Z"))
  }

  @Test func theLastMealTimeIsHalfPastThree() {
    #expect(FoodDay.lastMealMs("2026-03-14") == ms("2026-03-15T01:30:00Z"))
    // 03:30 doesn't exist on the spring night: moved forward to 04:30 summer time.
    #expect(FoodDay.lastMealMs("2026-03-28") == ms("2026-03-29T01:30:00Z"))
    // 03:30 happens twice on the autumn night: the second, in winter time.
    #expect(FoodDay.lastMealMs("2026-10-24") == ms("2026-10-25T01:30:00Z"))
  }
}
