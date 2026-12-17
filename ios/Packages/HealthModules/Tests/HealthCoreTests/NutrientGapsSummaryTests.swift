// Micronutrient intake's rows by exception and its fold of met rows (16a, UI
// patterns step 4B, 2026-11-24; the answer line went 2026-11-27). Specimen only, so no web fixture: the expected
// values come from the list worked out by hand in docs/decisions.md
// ("2026-11-24 — UI patterns…", the counting test's line).
import Testing

@testable import HealthCore

private func gap(
  _ key: String, _ status: GapStatus, pct: Double, kind: NnrValue.Kind = .ri, aboveUpper: Bool = false
) -> NutrientGap {
  NutrientGap(
    key: key, name: key, unit: "mg", kind: kind, avg: pct, target: 100, pct: pct, coverage: 1, status: status,
    note: nil,
    aboveUpper: aboveUpper ? .init(key: key, amount: 25, unit: "mg", scope: .supplements, avg: 30) : nil)
}

@Suite struct NutrientGapsSummaryTests {
  @Test func theHandWrittenList() {
    let s = NutrientGaps.summary([
      gap("vitamin D", .below, pct: 45),
      gap("salt", .over, pct: 130, kind: .limit),
      gap("folate", .below, pct: 92),
      gap("iodine", .unknown, pct: 60),
      gap("vitamin C", .met, pct: 140),
      gap("zinc", .met, pct: 300, aboveUpper: true),
      gap("calcium", .met, pct: 105),
      gap("vitamin B12", .met, pct: 210),
    ])
    #expect(s.attention.map(\.key) == ["vitamin D", "salt", "folate", "iodine", "zinc"])
    #expect(s.met.map(\.key) == ["vitamin C", "calcium", "vitamin B12"])
    #expect(s.metTitle == "3 targets met")
  }

  @Test func oneMet() {
    let s = NutrientGaps.summary([gap("folate", .below, pct: 92), gap("calcium", .met, pct: 105)])
    #expect(s.metTitle == "1 target met")
  }

  @Test func onlyAGap() {
    let s = NutrientGaps.summary([gap("vitamin D", .below, pct: 45)])
    #expect(s.attention.map(\.key) == ["vitamin D"])
    #expect(s.met.isEmpty)
  }
}
