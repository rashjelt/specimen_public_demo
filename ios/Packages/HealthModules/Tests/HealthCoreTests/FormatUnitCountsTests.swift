// A nicotine product named after its unit (UI critique step 1, answer 1a,
// 2026-11-27). Specimen only, so no web fixture: the expected values are
// written by hand in docs/decisions.md ("UI critique step 1: …").
import Testing

@testable import HealthCore

@Suite struct FormatUnitCountsTests {
  private func text(_ name: String?, _ unit: String, _ count: Double) -> String {
    Format.unitCounts([Format.UnitCount(name: name, unit: unit, count: count)])
  }

  @Test func aNameEndingWithItsUnitIsNotFollowedByItAgain() {
    #expect(text("Nicotine pouch", "pouch", 1) == "1 Nicotine pouch")
    #expect(text("Nicotine pouch", "pouch", 12) == "12 Nicotine pouches")
  }

  @Test func aNameEqualToItsUnitStillShowsTheUnitAlone() {
    #expect(text("Pouch", "pouch", 1) == "1 pouch")
  }

  @Test func otherNamesStayInFrontOfTheUnit() {
    #expect(text("Zyn", "pouch", 2) == "2 zyn pouches")
    #expect(text(nil, "cigarette", 8) == "8 cigarettes")
  }
}
