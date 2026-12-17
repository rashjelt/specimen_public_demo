// Widmark's r from height and weight (docs/audit-science-sleep-plan.md step
// B): Forrest's BMI formula with a height, Widmark's values without one.
// Expected values worked by hand in docs/decisions.md 2026-12-08 "… step B".
import Testing

@testable import HealthCore

private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.00005 }

@Suite struct BacTests {
  @Test func forrestWithAHeight() {
    // 63 kg, 165 cm: BMI 23.1405, r = 0.9367 − 0.01240 × 23.1405 = 0.6498.
    #expect(close(Bac.r(Bac.Body(sex: .female, weightKg: 63, heightCm: 165)), 0.6498))
    // 80 kg, 180 cm: BMI 24.6914, r = 1.0181 − 0.01213 × 24.6914 = 0.7186.
    #expect(close(Bac.r(Bac.Body(sex: .male, weightKg: 80, heightCm: 180)), 0.7186))
    // The same woman as intersex or unspecified: (0.6498 + 0.7374) / 2 = 0.6936.
    #expect(close(Bac.r(Bac.Body(sex: .intersex, weightKg: 63, heightCm: 165)), 0.6936))
    #expect(close(Bac.r(Bac.Body(sex: .unspecified, weightKg: 63, heightCm: 165)), 0.6936))
  }

  @Test func widmarkWithoutAHeight() {
    #expect(Bac.r(Bac.Body(sex: .female, weightKg: 63)) == 0.55)
    #expect(Bac.r(Bac.Body(sex: .male, weightKg: 80)) == 0.68)
    #expect(close(Bac.r(Bac.Body(sex: .intersex, weightKg: 63)), 0.615))
  }
}
