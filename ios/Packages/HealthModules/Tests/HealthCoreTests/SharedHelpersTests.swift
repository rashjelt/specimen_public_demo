// Audit cleanup step 4: the helpers HealthCore had in two or more copies,
// now one each. The fixture tests cover the usual cases; these cover what
// changed: a bad day or time no longer crashes.
import Foundation
import Testing

@testable import HealthCore

@Suite struct SharedHelpersTests {
  @Test func aDayNumberIsWholeDaysSince1970() {
    // By hand: 2000-01-01 is day 10 957; 25 years with 7 leap days to
    // 2025-01-01 = 20 089; + 365 = 20 454 on 2026-01-01; 6 December is the
    // year's 340th day, so + 339 = 20 793.
    #expect(FoodDay.dayNumber("2026-12-06") == 20_793)
    #expect(FoodDay.dayNumber("not a day") == nil)
    #expect(WeightTrend.daysBetween("2026-03-28", "2026-03-30") == 2)  // over the spring change
    #expect(OuraDocuments.daysBetween("2026-10-24", "2026-10-26") == 2)  // over the autumn change
    #expect(OuraDocuments.daysBetween("bad", "2026-10-26") == 0)
  }

  @Test func aScheduleOnABadDayIsNotDue() {
    let every2 = Schedule(id: "s", ref: .product("p"), everyDays: 2, startDay: "2026-12-01")
    #expect(Routine.isDue(every2, day: "2026-12-03"))
    #expect(!Routine.isDue(every2, day: "2026-12-04"))
    #expect(!Routine.isDue(every2, day: "2026-12-xx"))
    #expect(!Routine.isDue(Schedule(id: "s", ref: .product("p"), everyDays: 2, startDay: "bad"), day: "2026-12-03"))
  }

  @Test func aNicotineEntryWithABadTimeIsSkipped() {
    let pouch = { (at: String) in IntakeLog(substance: "nicotine", dose: 1, content: [], takenAt: at, name: "Pouch", unit: "pouch") }
    let window = (from: parseMs("2026-12-06T00:00:00Z")!, to: parseMs("2026-12-07T00:00:00Z")!)
    let t = Exposures.nicotineTotals([pouch("2026-12-06T10:00:00Z"), pouch("yesterday"), pouch("2026-12-06T18:00:00Z")])
    #expect(t.units == 2)
    #expect(t.lastAt == "2026-12-06T18:00:00Z")
    #expect(t.lastMs == parseMs("2026-12-06T18:00:00Z"))
    let s = Exposures.nicotineIn([pouch("bad"), pouch("2026-12-06T09:00:00Z")], from: window.from, to: window.to)
    #expect(s.units == 1)
    #expect(s.lastAt == "2026-12-06T09:00:00Z")
  }

  @Test func theLastMealIsTheLatestByTheMinutesGiven() {
    // The later of two equal times wins, as both copies did.
    let minutes: (String) -> Double = { $0.hasPrefix("b") ? 100 : $0.hasPrefix("c") ? 300 : 300 }
    #expect(Nutrition.lastMealAt(["a", nil, "c", "b"], minutes: minutes) == "c")
    #expect(Nutrition.lastMealAt([nil], minutes: minutes) == nil)
  }
}
