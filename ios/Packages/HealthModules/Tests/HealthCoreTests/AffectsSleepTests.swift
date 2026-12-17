// A supplement's Affects sleep settings (late doses plan step 2,
// 2026-11-25): the edit card's "Late:" line, the half-life's range, and
// items sharing a name. Specimen only, so no web fixture.
import Foundation
import Testing

@testable import HealthCore

@Suite struct AffectsSleepTests {
  /// Hand calculation (decisions.md 2026-11-25): 100 mg with an 8 h
  /// half-life, late within 9 h: 100 × 0.5^(9 ÷ 8) = 100 × 0.5^1.125 = 45.850 mg.
  @Test func theLateLineIsWhatOneDoseLeavesAtTheLimit() {
    let left = AffectsSleep.leftAfter(strength: 100, hours: 9, halfLife: 8)
    #expect(abs(left - 45.850) < 0.001)
    #expect(
      AffectsSleep.lateLine(strength: 100, unit: "mg", hours: 9, halfLife: 8)
        == "Late: 45.9 mg or more still in your body when you fall asleep.")
  }

  @Test func theHalfLifeIsKeptAsTypedOrRefused() {
    #expect(LoggedInput.halfLifeError(8.25) == nil && LoggedInput.halfLifeError(100) == nil)
    #expect(LoggedInput.halfLifeError(0) == "Half-life: more than 0, at most 100 h")
    #expect(LoggedInput.halfLifeError(100.5) == "Half-life: more than 0, at most 100 h")
    #expect(LoggedInput.halfLifeError(8.255) == "Half-life: at most 2 decimals")
  }

  @Test func anHoursFieldIsEmptyANumberOrRefused() {
    #expect(AffectsSleep.typedHours(" ", check: LoggedInput.sleepHoursError) == (nil, nil))
    #expect(AffectsSleep.typedHours("7,5", check: LoggedInput.sleepHoursError) == (7.5, nil))
    #expect(AffectsSleep.typedHours("25", check: LoggedInput.sleepHoursError) == (25, "Hours: more than 0, at most 24"))
    #expect(AffectsSleep.typedHours("x", check: LoggedInput.sleepHoursError) == (nil, "Type the hours as a number"))
  }

  @Test func itemsSharingANameTakeTheLongestHalfLifeAndNegativeWins() {
    let s = SupplementSwitches.of([
      (name: "Stimulant", sleepHours: 9, halfLife: 7, positive: false, inInsights: true),
      (name: "stimulant", sleepHours: 9, halfLife: 8, positive: true, inInsights: true),
      (name: "Melatonin", sleepHours: 4, halfLife: 1, positive: true, inInsights: true),
      // Switched off: its half-life and effect count for nothing.
      (name: "Zinc", sleepHours: nil, halfLife: 5, positive: true, inInsights: true),
    ])
    let stim = NightSummaries.supplementKey("Stimulant")
    let mel = NightSummaries.supplementKey("Melatonin")
    #expect(s.halfLives == [stim: 8, mel: 1])
    #expect(s.positive == [mel])
  }
}
