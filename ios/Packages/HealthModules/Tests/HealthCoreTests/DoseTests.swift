// Substances and sleep counts a big-dose night as a caffeine night on the
// phone (the sleep plan's answer 2). Hand values (decisions.md 2026-12-08):
// 220 mg 13 h before sleep leaves 220 × 0.5^3.25 = 23.12 mg at a 4 h
// half-life, under Normal's 50 mg caffeine-free level, so before the big-dose
// rule the night was clean; 220 mg is over 217.5 mg within 13.2 h.
import Testing

@testable import HealthCore

private func night(_ mg: Double, _ hoursBefore: Double) -> DoseNight {
  let doses = [CaffeineDose(mg: mg, hoursBefore: hoursBefore)]
  return DoseNight(
    day: "2026-11-26", source: .oura, bedtimeMin: -30, alcoholG: 0, nicotine: 0,
    caffeineLeftMg: CaffeineClearance.leftOf(doses), caffeineDoses: doses, lengthMin: nil, nightOut: false, supplements: [:],
    outcomes: [:])
}

@Suite struct DoseTests {
  @Test func aBigDoseNightIsACaffeineNightOnThePhone() {
    let phone = DoseOptions.phone(.normal)
    let big = night(220, 13)
    #expect(abs(big.caffeineLeftMg - 23.12) < 0.005)
    #expect(Dose.isExposed(big, .caffeine, phone))
    #expect(!Dose.isClean(big, phone))
    // 13.5 h before: no big dose, so clean as before.
    #expect(!Dose.isExposed(night(220, 13.5), .caffeine, phone))
    #expect(Dose.isClean(night(220, 13.5), phone))
  }

  @Test func theWebRuleIsUnchanged() {
    // The fixed web fixture's rule: from 50 mg left exposed, under 25 clean.
    let big = night(220, 13)
    #expect(!Dose.isExposed(big, .caffeine, .web))
    #expect(Dose.isClean(big, .web))
  }
}
