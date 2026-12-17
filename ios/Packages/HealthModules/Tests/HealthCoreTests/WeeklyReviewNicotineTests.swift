// Last week review's Nicotine as counts by unit (UI patterns step 4B,
// 2026-11-24). Specimen only, so no web fixture: the expected values come from
// the week worked out by hand in docs/decisions.md ("2026-11-24 — UI
// patterns…", the Nicotine test's line).
import Testing

@testable import HealthCore

private func nicotine(_ day: String, _ dose: Double, _ unit: String) -> IntakeLog {
  IntakeLog(substance: "nicotine", dose: dose, content: [], takenAt: "\(day)T12:00:00Z", unit: unit)
}

@Suite struct WeeklyReviewNicotineTests {
  @Test func countsByUnitOverLastWeek() {
    let intake =
      ["2026-11-16", "2026-11-17", "2026-11-18", "2026-11-19"].map { nicotine($0, 3, "pouch") }
      + ["2026-11-20", "2026-11-21"].map { nicotine($0, 4, "cigarette") }
    let byDay = Exposures.substancesByDay([], intake) { String($0.prefix(10)) }
    let r = Today.weeklyReview(
      today: "2026-11-24", days: [:], goal: { _ in nil }, proteinTarget: nil, trend: [], sessions: [], runs: [],
      nights: [], hrvSource: nil, photos: nil, substances: byDay)
    let n = try! #require(r.nicotine)
    #expect(Format.unitCounts(n.byUnit) == "12 pouches + 8 cigarettes")
    #expect(n.days == 6)
    #expect(n.units == 20)
  }

  @Test func aDayWithoutNicotineHasNoRows() {
    let byDay = Exposures.substancesByDay([], [nicotine("2026-11-16", 2, "pouch")]) { String($0.prefix(10)) }
    #expect(byDay["2026-11-16"]?.nicotineByUnit == [Format.UnitCount(name: "", unit: "pouch", count: 2)])
  }
}
