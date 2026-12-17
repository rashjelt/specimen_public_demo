// A counted log's mg on Taken today and the night's list (the 2026-11-28
// fault: a 6 mg pouch read "1 pouch, 6.0 mg"). Expected values by hand:
// the strength as typed times the dose, whole without a decimal.
import Testing

@testable import HealthCore

@Suite struct IntakeTextTests {
  @Test func aWholeStrengthHasNoDecimal() {
    #expect(Intake.countDetail(dose: 1, unit: "pouch", mg: 6) == "1 pouch, 6 mg")
    #expect(Intake.countDetail(dose: 2, unit: "pouch", mg: 12) == "2 pouch, 12 mg")
  }

  @Test func aDecimalStrengthKeepsItsDecimals() {
    #expect(Intake.countDetail(dose: 1, unit: "pouch", mg: 1.5) == "1 pouch, 1.5 mg")
    #expect(Intake.countDetail(dose: 1, unit: "cigarette", mg: 0.125) == "1 cigarette, 0.125 mg")
    // 12.5 mg kept: the old rule showed 10 mg and up without decimals ("13 mg").
    #expect(Intake.countDetail(dose: 1, unit: "pouch", mg: 12.5) == "1 pouch, 12.5 mg")
    // 1.5 × 0.4 is 0.6000000000000001 in binary: read back as 0.6.
    #expect(Intake.mgText(1.5 * 0.4) == "0.6")
  }

  @Test func noStrengthNoMg() {
    #expect(Intake.countDetail(dose: 1, unit: "pouch", mg: nil) == "1 pouch")
  }
}
