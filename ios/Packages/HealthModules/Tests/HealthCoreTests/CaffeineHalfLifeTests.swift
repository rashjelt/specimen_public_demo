import Foundation
import Testing

@testable import HealthCore

/// Specimen's own caffeine rules (2026-11-11): the half-life in use, and the
/// Substances line with nothing today.
@Suite struct CaffeineHalfLifeTests {
  @Test func theHalfLifeInUseFollowsTheChoice() {
    #expect(HalfLifeSource.nights.hours(fittedH: nil, ownH: 7) == 4)
    #expect(HalfLifeSource.nights.hours(fittedH: 5.5, ownH: 7) == 5.5)
    #expect(HalfLifeSource.average.hours(fittedH: 5.5, ownH: 7) == 4)
    #expect(HalfLifeSource.own.hours(fittedH: 5.5, ownH: 6.25) == 6.25)
    #expect(HalfLifeSource.own.hours(fittedH: 5.5, ownH: nil) == 4)
    #expect(HalfLifeSource.own.hours(fittedH: nil, ownH: 30) == 4)
  }

  @Test func aLongerHalfLifeLeavesMoreAtSleepOnset() {
    let doses = [CaffeineDose(mg: 100, hoursBefore: 8)]
    #expect(CaffeineClearance.leftOf(doses) == 25)
    #expect(CaffeineClearance.leftOf(doses, halfLifeH: 8) == 50)
  }

  /// The fit finds a half-life it was given (the sleep plan's step F, 13a;
  /// decisions.md 2026-12-08 step F): 60 nights, one 200 mg dose each,
  /// 2 to 14 h before sleep onset; deep sleep 80 − 10 × the mg left at the
  /// true half-life / 100, plus a fixed wobble of −0.6 to +0.6 min. At 6 h a
  /// dose 2 h before leaves 200 × 0.5^(2/6) = 158.7 mg (deep 64.1), 14 h
  /// before 39.7 mg (deep 76.0). The fitted median lands within 0.5 h (one
  /// grid step) of 6 h, and of 3 h for a 3 h truth.
  @Test(arguments: [6.0, 3.0]) func theFitFindsAKnownHalfLife(_ trueH: Double) {
    let nights = (0..<60).map { i -> DoseNight in
      let hours = 2 + 12 * Double(i) / 59
      let doses = [CaffeineDose(mg: 200, hoursBefore: hours)]
      let wobble = 0.3 * Double(i % 5 - 2)
      let deep = 80 - 10 * CaffeineClearance.leftOf(doses, halfLifeH: trueH) / 100 + wobble
      return DoseNight(
        day: FoodDay.addDays("2026-01-01", i), source: .oura, bedtimeMin: -30, alcoholG: 0, nicotine: 0,
        caffeineLeftMg: CaffeineClearance.leftOf(doses), caffeineDoses: doses, lengthMin: nil, nightOut: false,
        supplements: [:], outcomes: [.deep: deep])
    }
    guard case .fitted(let h, _, _, let n) = CaffeineHalfLife.fit(nights) else {
      Issue.record("no fit at \(trueH) h")
      return
    }
    #expect(abs(h - trueH) <= 0.5 && n == 60, "fitted \(h) h for \(trueH) h")
  }

  @Test func noneTodaySaysOnlyThatOnThePhone() {
    let now = Date(timeIntervalSince1970: 1_762_840_800)
    let later = now.addingTimeInterval(3600)
    #expect(Format.caffeineLine(mg: 0, clearAt: later, now: now, tonight: false, noneWithClear: false) == "None today")
    #expect(Format.caffeineLine(mg: 0, clearAt: later, now: now, tonight: false).hasPrefix("None today, mostly cleared by"))
  }
}
