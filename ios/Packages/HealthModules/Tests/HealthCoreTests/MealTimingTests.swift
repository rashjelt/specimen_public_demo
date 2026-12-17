// Eating before bed (2026-11-12): matched nights below 5 late and 5
// early nights, the fit from there; left-out nights; the protein line. Specimen
// only, so no web fixture.
import Foundation
import Testing

@testable import HealthCore

private func night(
  _ i: Int, gapMin: Double?, hrv: Double, bedtimeMin: Double = -30, alcoholG: Double = 0, nicotine: Double = 0,
  nightOut: Bool = false, caffeineLeftMg: Double = 0
) -> DoseNight {
  DoseNight(
    day: FoodDay.addDays("2026-10-01", i), source: .oura, bedtimeMin: bedtimeMin, alcoholG: alcoholG, nicotine: nicotine,
    caffeineLeftMg: caffeineLeftMg, caffeineDoses: [], lengthMin: nil, nightOut: nightOut, supplements: [:],
    outcomes: [.hrv: hrv], mealGapMin: gapMin)
}

/// `late` nights with a 2 h gap and HRV −5, `early` with 4 h and HRV +5.
private func nights(late: Int, early: Int) -> [DoseNight] {
  (0..<late).map { night($0, gapMin: 120, hrv: -5, bedtimeMin: Double($0 % 3) * 20) }
    + (0..<early).map { night(100 + $0, gapMin: 240, hrv: 5, bedtimeMin: Double($0 % 3) * 20 - 10) }
}

@Suite struct MealTimingTests {
  @Test func matchedBelowFiveAndFiveThenTheFit() {
    let few = MealTiming.response(nights(late: 4, early: 9), .hrv)
    #expect(few.late == 4 && few.early == 9 && few.nights == 13)
    guard case .matched(let m) = few.kind else {
      Issue.record("Expected matched, got \(few.kind)")
      return
    }
    // Each late night against the early nights in bed within 2 h: −5 − 5.
    #expect(m.points.count == 4 && m.unmatched == 0 && m.matchedClean == 9)
    #expect(m.meanDiff.map { abs($0 - -10) < 0.5 } == true)
    #expect(m.points.allSatisfy { $0.x == 2 })

    let fewEarly = MealTiming.response(nights(late: 9, early: 4), .hrv)
    if case .matched = fewEarly.kind {} else { Issue.record("Expected matched, got \(fewEarly.kind)") }

    let enough = MealTiming.response(nights(late: 5, early: 5), .hrv)
    guard case .regression(let f) = enough.kind else {
      Issue.record("Expected the fit, got \(enough.kind)")
      return
    }
    #expect(f.n == 10 && !f.adjustedFor.contains("meal"))
  }

  @Test func noLateOrNoEarlyNightsIsNone() {
    #expect(MealTiming.response(nights(late: 0, early: 8), .hrv).kind == .none)
    #expect(MealTiming.response(nights(late: 6, early: 0), .hrv).kind == .none)
    #expect(MealTiming.response([], .hrv) == MealTimingResult(outcome: .hrv, source: nil, nights: 0, late: 0, early: 0, leftOut: 0, kind: .none))
  }

  @Test func leftOutAndUntimedNights() {
    let base = nights(late: 4, early: 6)
    let out = [
      night(200, gapMin: 60, hrv: -30, nightOut: true),
      night(201, gapMin: 60, hrv: -30, alcoholG: 20),
      night(202, gapMin: 300, hrv: -30, nicotine: 2),
      // Untimed: neither analysed nor counted as left out, even with alcohol.
      night(203, gapMin: nil, hrv: 0),
      night(204, gapMin: nil, hrv: 0, alcoholG: 30),
    ]
    let r = MealTiming.response(base + out, .hrv)
    #expect(r.leftOut == 3 && r.nights == 10 && r.late == 4 && r.early == 6)
    // Alcohol under 10 g isn't left out.
    #expect(MealTiming.response(base + [night(205, gapMin: 60, hrv: -5, alcoholG: 5)], .hrv).late == 5)
  }

  @Test func theSplitIsThreeHours() {
    #expect(MealTiming.isLate(179) && !MealTiming.isLate(180))
  }

  @Test func effectPerHourHasTheDataSign() {
    // HRV moves 3 log points per hour of gap; bedtime and caffeine vary on their own.
    func list(_ sign: Double) -> [DoseNight] {
      (0..<24).map { i in
        let gapH = 1 + Double(i % 6) * 0.75
        return night(
          i, gapMin: gapH * 60, hrv: sign * (3 * gapH + Double((i * 7) % 5) * 0.4 - 1),
          bedtimeMin: Double((i * 5) % 7) * 15 - 45, caffeineLeftMg: Double((i * 3) % 4) * 20)
      }
    }
    guard case .regression(let up) = MealTiming.response(list(1), .hrv).kind,
      case .regression(let down) = MealTiming.response(list(-1), .hrv).kind
    else {
      Issue.record("Expected the fit")
      return
    }
    #expect(up.effect.estimate > 0 && up.effect.low > 0)
    #expect(down.effect.estimate < 0 && down.effect.high < 0)
    #expect(Set(up.adjustedFor) == ["caffeine", "bedtime"])
    #expect(up.points.map(\.x).max()! == 4.75)
  }

  @Test func proteinCounts() {
    let list = [
      night(0, gapMin: 240, hrv: 0), night(1, gapMin: 200, hrv: 0), night(2, gapMin: 180, hrv: 0),
      night(3, gapMin: 90, hrv: 0), night(4, gapMin: 30, hrv: 0),
      // No meal time, or not a logged day: not counted.
      night(5, gapMin: nil, hrv: 0), night(6, gapMin: 300, hrv: 0),
    ]
    var protein: [String: Double] = [:]
    for (i, g) in [160, 120, 150, 151, 90, 200].enumerated() { protein[FoodDay.addDays("2026-10-01", i)] = Double(g) }
    #expect(
      MealTiming.protein(list, proteinByDay: protein, targetG: 150)
        == MealProtein(earlyMet: 2, early: 3, lateMet: 1, late: 2))
    #expect(MealTiming.protein(list, proteinByDay: protein, targetG: nil) == nil)
    // The same day twice counts once.
    #expect(MealTiming.protein([list[0], list[0]], proteinByDay: protein, targetG: 150)?.early == 1)
  }
}
