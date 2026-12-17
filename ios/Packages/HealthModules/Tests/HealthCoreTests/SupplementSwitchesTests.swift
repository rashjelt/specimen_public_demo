// A supplement's two switches (2026-11-21): Affects sleep and recovery marks
// a night when a dose falls within its hours before sleep, and leaves that
// night out of the other analyses; Show in Insights off hides it. Specimen only,
// so no web fixture.
import Foundation
import Testing

@testable import HealthCore

private let onset = parseMs("2026-11-20T21:30:00Z")!

private func dose(_ at: String, _ name: String = "Stimulant", hours: Double = 15) -> Exposure {
  Exposure(at: at, alcoholG: 0, drinks: 0, nicotine: 0, substance: name, hours: hours)
}

private func night(_ i: Int, affects: Set<String> = [], supplements: [String: Double?] = [:]) -> DoseNight {
  DoseNight(
    day: FoodDay.addDays("2026-10-01", i), source: .oura, bedtimeMin: -30, alcoholG: 0, nicotine: 0, caffeineLeftMg: 0,
    caffeineDoses: [], lengthMin: nil, nightOut: false, supplements: supplements, outcomes: [.hrv: 0], mealGapMin: 120,
    affectsSleep: affects)
}

@Suite struct SupplementSwitchesTests {
  @Test func aDoseWithinItsHoursMarksTheNightAndNamesIt() {
    // 07:00 is 14.5 h before 21:30: inside 15 h, outside 12 h.
    let m = Marks.at(onset, [dose("2026-11-20T07:00:00Z")])
    #expect(m?.substances == ["Stimulant"])
    #expect(m.map(Marks.text) == "Stimulant")
    #expect(Marks.at(onset, [dose("2026-11-20T07:00:00Z", hours: 12)]) == nil)
    // After sleep began, or a day earlier: not this night's.
    #expect(Marks.at(onset, [dose("2026-11-20T22:00:00Z")]) == nil)
    #expect(Marks.at(onset, [dose("2026-11-19T06:00:00Z")]) == nil)
  }

  @Test func theLongerWindowDoesntWidenAlcoholOrNicotine() {
    let drink = Exposure(at: "2026-11-20T08:00:00Z", alcoholG: 24, drinks: 2, nicotine: 0)
    let pouch = Exposure(at: "2026-11-20T14:00:00Z", alcoholG: 0, drinks: 0, nicotine: 1)
    // 13.5 h and 7.5 h before: outside alcohol's 12 h and nicotine's 6 h.
    #expect(Marks.at(onset, [drink, pouch, dose("2026-11-19T20:00:00Z", hours: 24)]) == nil)
    let m = Marks.at(onset, [drink, dose("2026-11-20T09:00:00Z"), dose("2026-11-20T10:00:00Z", "Caffeine pill"),
      Exposure(at: "2026-11-20T20:00:00Z", alcoholG: 0, drinks: 0, nicotine: 1)])
    #expect(m?.substances == ["Caffeine pill", "Stimulant"] && m?.alcoholG == 0)
    #expect(m.map(Marks.text) == "nicotine, Caffeine pill and Stimulant")
  }

  @Test func itemsSharingANameCombine() {
    let s = SupplementSwitches.of([
      (name: "Stimulant", sleepHours: 10, halfLife: nil, positive: false, inInsights: false),
      (name: "stimulant ", sleepHours: 15, halfLife: nil, positive: false, inInsights: false),
      (name: "Melatonin", sleepHours: nil, halfLife: nil, positive: false, inInsights: false),
      (name: "Melatonin", sleepHours: nil, halfLife: nil, positive: false, inInsights: true),
      (name: "Zinc", sleepHours: nil, halfLife: nil, positive: false, inInsights: true),
    ])
    let stim = NightSummaries.supplementKey("Stimulant")
    #expect(s.sleepHours == [stim: 15])
    // Hidden only when every item of the name is off.
    #expect(s.hidden == [stim])
  }

  @Test func aNightAfterOneIsLeftOutExceptFromItsOwnComparison() {
    let stim = NightSummaries.supplementKey("Stimulant")
    let flagged = night(1, affects: [stim], supplements: [stim: 600])
    #expect(SupplementResponse.isLeftOut(flagged))
    #expect(!SupplementResponse.isLeftOut(flagged, except: stim))
    #expect(SupplementResponse.isLeftOut(flagged, except: "zinc"))
    let kept = SupplementResponse.nights([flagged, night(2)], since: "2026-10-01", key: stim)
    #expect(kept.nights.count == 2 && kept.leftOut == 0)
    let other = SupplementResponse.nights([flagged, night(2)], since: "2026-10-01", key: "zinc")
    #expect(other.nights.count == 1 && other.leftOut == 1)
    // Last meal → bed leaves it out too.
    #expect(MealTiming.response([flagged, night(2)], .hrv).leftOut == 1)
  }

  @Test func aHiddenItemIsntNamedAsTakenTogether() {
    let c = SupplementResponse.confounding(
      [night(1, supplements: ["zinc": 60, "melatonin": 30]), night(2)], key: "zinc", among: ["zinc"])
    #expect(c.together.isEmpty)
    let all = SupplementResponse.confounding([night(1, supplements: ["zinc": 60, "melatonin": 30]), night(2)], key: "zinc")
    #expect(all.together.map(\.key) == ["melatonin"])
  }

  @Test func hoursAreKeptAsTypedOrRefused() {
    #expect(LoggedInput.sleepHoursError(15.5) == nil && LoggedInput.sleepHoursError(24) == nil)
    #expect(LoggedInput.sleepHoursError(0) != nil && LoggedInput.sleepHoursError(24.5) != nil)
    #expect(LoggedInput.sleepHoursError(1.255) == "Hours: at most 2 decimals")
  }
}
