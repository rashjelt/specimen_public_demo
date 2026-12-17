// A photo day's weight (UI critique step 5, answer 8, 2026-11-27). The
// user's own rule, so no web fixture: the weeks and their arithmetic are
// written by hand in docs/decisions.md ("UI critique step 5: …").
import Testing

@testable import HealthCore

@Suite struct PhotoDayWeightTests {
  /// Weigh-ins in November 2026 by day of the month.
  private func week(_ days: [(Int, Double)]) -> [TrendPoint] {
    days.map { TrendPoint(date: String(format: "2026-11-%02d", $0.0), kg: $0.1, trend: $0.1) }
  }

  private func shown(_ kg: Double?) -> String { Format.num(kg, 1) }

  @Test func theSideWithFewerSetsTheCountNearestFirst() {
    // 9th, 10th, 12th: (62.0 + 61.8 + 62.3) / 3 = 62.03.
    let w = Photos.dayWeight(week([(7, 62.4), (9, 62.0), (10, 61.8), (12, 62.3)]), on: "2026-11-10")
    #expect(shown(w) == "62.0")
  }

  @Test func noWeighInOnTheDayAveragesOneFromEachSide() {
    // 8th and 11th: (63.0 + 62.0) / 2 = 62.5.
    let w = Photos.dayWeight(week([(8, 63.0), (11, 62.0), (13, 61.0)]), on: "2026-11-10")
    #expect(w == 62.5)
  }

  @Test func noneAfterGivesTheDayAlone() {
    #expect(Photos.dayWeight(week([(9, 62.0), (10, 61.8)]), on: "2026-11-10") == 61.8)
  }

  @Test func oneSideOnlyWithNothingOnTheDayGivesNoWeight() {
    #expect(Photos.dayWeight(week([(9, 62.0)]), on: "2026-11-10") == nil)
    #expect(Photos.dayWeight([], on: "2026-11-10") == nil)
  }

  @Test func aWeighInFourDaysAwayIsNotCounted() {
    // 6th and 14th are 4 days out: only the 10th counts.
    #expect(Photos.dayWeight(week([(6, 63.0), (10, 61.8), (14, 60.0)]), on: "2026-11-10") == 61.8)
    // 6th and 11th: the 6th is out, so one side is empty and the day has none.
    #expect(Photos.dayWeight(week([(6, 63.0), (11, 62.0)]), on: "2026-11-10") == nil)
    // 3 days out still counts: 7th and 13th, (63.0 + 61.0) / 2 = 62.0.
    #expect(Photos.dayWeight(week([(7, 63.0), (13, 61.0)]), on: "2026-11-10") == 62.0)
  }
}
