// The weight trend's cases, plus the chart's rules and the
// rounding traps (jsRound).
import Foundation
import Testing

@testable import HealthCore

private func at(_ iso: String) -> Date { Timestamp.parse(iso)! }
private func pts(_ trends: [(String, Double)]) -> [TrendPoint] {
  trends.map { TrendPoint(date: $0.0, kg: $0.1, trend: $0.1) }
}

@Suite struct WeightTrendTests {
  @Test func dayKeyUsesTheTimeZoneNotUtc() {
    // 22:30 UTC on the 17th is 01:30 on the 18th in Helsinki (UTC+3).
    #expect(FoodDay.dayKey(at("2026-10-17T22:30:00Z")) == "2026-10-18")
    #expect(FoodDay.dayKey(at("2026-10-17T22:30:00Z"), timeZone: TimeZone(identifier: "UTC")!) == "2026-10-17")
  }

  @Test func daysBetweenCountsWholeDaysAcrossDst() {
    #expect(WeightTrend.daysBetween("2026-10-18", "2026-10-25") == 7)
    #expect(WeightTrend.daysBetween("2026-10-24", "2026-10-26") == 2)  // DST ends 25th
    #expect(WeightTrend.daysBetween("2026-10-18", "2026-10-18") == 0)
  }

  @Test func dailyWeightsKeepsTheEarliestPerLocalDay() {
    let out = WeightTrend.dailyWeights([
      (at("2026-10-18T15:00:00Z"), 81),  // afternoon
      (at("2026-10-18T04:00:00Z"), 80),  // morning
      (at("2026-10-16T04:00:00Z"), 80.6),
    ])
    #expect(out == [DailyWeight(date: "2026-10-16", kg: 80.6), DailyWeight(date: "2026-10-18", kg: 80)])
    #expect(WeightTrend.dailyWeights([]) == [])
  }

  @Test func ewmaStartsAtTheFirstWeightAndMovesAlpha() {
    let t = WeightTrend.ewma(
      [.init(date: "2026-10-01", kg: 80), .init(date: "2026-10-02", kg: 81), .init(date: "2026-10-03", kg: 79)],
      alpha: 0.1)
    #expect(t[0].trend == 80)
    #expect(abs(t[1].trend - 80.1) < 1e-9)
    #expect(abs(t[2].trend - 79.99) < 1e-9)
    #expect(t.map(\.kg) == [80, 81, 79])
  }

  @Test func biggerStepAfterAGap() {
    let t = WeightTrend.ewma([.init(date: "2026-10-01", kg: 80), .init(date: "2026-10-04", kg: 83)], alpha: 0.1)
    let a = 1 - pow(0.9, 3.0)
    #expect(abs(t[1].trend - (80 + a * 3)) < 1e-9)
  }

  @Test func aGapEqualsLoggingThatWeightEveryMissedDay() {
    let gapped = WeightTrend.ewma([.init(date: "2026-10-01", kg: 80), .init(date: "2026-10-04", kg: 83)])
    let daily = WeightTrend.ewma([
      .init(date: "2026-10-01", kg: 80), .init(date: "2026-10-02", kg: 83),
      .init(date: "2026-10-03", kg: 83), .init(date: "2026-10-04", kg: 83),
    ])
    #expect(abs(gapped[1].trend - daily[3].trend) < 1e-9)
  }

  @Test func smoothsANoisyFlatSeries() {
    let daily = (0..<60).map { i in
      DailyWeight(date: FoodDay.addDays("2026-08-01", i), kg: i % 2 == 0 ? 79 : 81)
    }
    let last = WeightTrend.ewma(daily).last!.trend
    #expect(last > 79.7 && last < 80.3)
    #expect(WeightTrend.ewma([]).isEmpty)
  }

  @Test func changeIsLatestMinusSevenPlusDaysEarlier() {
    let p = pts([("2026-10-01", 81), ("2026-10-10", 80.5), ("2026-10-15", 80.2), ("2026-10-18", 80)])
    #expect(abs(WeightTrend.change(p, days: 7)! - -0.5) < 1e-9)
    #expect(abs(WeightTrend.change(pts([("2026-10-11", 80.4), ("2026-10-18", 80)]))! - -0.4) < 1e-9)
    #expect(WeightTrend.change(pts([("2026-10-15", 80), ("2026-10-18", 79)])) == nil)
    #expect(WeightTrend.change([]) == nil)
  }

  @Test func trendOnTakesTheLatestOnOrBefore() {
    let p = pts([("2026-10-01", 81), ("2026-10-10", 80.5)])
    #expect(WeightTrend.on(p, "2026-09-30") == nil)
    #expect(WeightTrend.on(p, "2026-10-09")?.date == "2026-10-01")
    #expect(WeightTrend.on(p, "2026-10-10")?.date == "2026-10-10")
  }

  @Test func changeLabels() {
    #expect(WeightTrend.changeLabel(-0.42) == "▼ −0.4")
    #expect(WeightTrend.changeLabel(0.2) == "▲ +0.2")
    #expect(WeightTrend.changeLabel(-0.04) == "±0.0")
    // Math.round(-0.5) is −0: "±0.0", where Swift's rounding would say −0.1.
    #expect(WeightTrend.changeLabel(-0.05) == "±0.0")
  }

  @Test func rangesCutAtTodayMinusDays() {
    let p = pts([("2026-08-08", 82), ("2026-08-09", 81.5), ("2026-10-10", 80), ("2026-11-08", 79)])
    #expect(WeightTrend.inRange(p, .month, today: "2026-11-08").map(\.date) == ["2026-10-10", "2026-11-08"])
    // 91 days before 8.11. is 9.8.
    #expect(WeightTrend.inRange(p, .quarter, today: "2026-11-08").count == 3)
    #expect(WeightTrend.inRange(p, .all, today: "2026-11-08").count == 4)
  }

  @Test func yDomainIsWholeEvenAndPadded() {
    #expect(WeightTrend.yDomain(pts([("2026-10-01", 80.2), ("2026-10-02", 81.1)])) == 79...83)
    #expect(WeightTrend.yDomain(pts([("2026-10-01", 80.6), ("2026-10-02", 81.4)])) == 80...82)
  }
}

@Suite struct JSRoundTests {
  @Test func halvesGoUp() {
    #expect(jsRound(2.5) == 3)
    #expect(jsRound(-2.5) == -2)
    #expect(jsRound(-0.5).sign == .minus && jsRound(-0.5) == 0)
    #expect(jsRound(0.49999999999999994) == 0)
    #expect(jsRound(-3.7) == -4)
  }

  // Weigh-ins are no longer rounded (docs/audit-save-failures-plan.md step
  // 3); the half that check leaned on stays checked here.
  @Test func aHalfAfterScalingGoesUp() {
    #expect(jsRound(80.125 * 100) == 8013)
  }
}
