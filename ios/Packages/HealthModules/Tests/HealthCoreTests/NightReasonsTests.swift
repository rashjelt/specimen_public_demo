// Today's card line, the night-out split and the edit card's line (late
// doses plan, 2026-11-25, rules 4 and 5). Expected values are the plan's
// words, written by hand; the counts by hand: half of 60 is 30, so an aid
// late on 29 of the 60 nights before shows and on 30 doesn't; 1 in 4 of 60
// is 15, so 15 nights are left out and 16 are the normal.
import Foundation
import Testing

@testable import HealthCore

private func night(_ i: Int, _ mark: NightMark?) -> Night {
  let day = FoodDay.addDays("2026-01-01", i)
  return Night(day: day, source: .oura, onset: "\(FoodDay.addDays(day, -1))T22:00:00Z", asleepS: 27_000, hrv: 50, mark: mark)
}

private func mark(
  _ items: [String] = [], aids: [String] = [], caffeine: Bool = false, nicotine: Double = 0, alcoholG: Double = 0
) -> NightMark {
  NightMark(
    alcoholG: alcoholG, drinks: alcoholG > 0 ? 2 : 0, nicotine: nicotine, substances: items, caffeineLate: caffeine, aids: aids)
}

/// The last night after `before` nights, the aid late on the first `late` of them.
private func afterAid(late: Int, before: Int = 60, _ last: NightMark) -> NightMark {
  let nights = (0..<before).map { night($0, $0 < late ? mark(aids: ["Melatonin"]) : nil) } + [night(before, last)]
  return LateDoses.withPatterns(nights).last!.mark!
}

private func line(_ m: NightMark) -> String? { NightReasons.line(NightReasons.reasons(m), frequentAids: m.frequentAids) }

@Suite struct NightReasonsTests {
  @Test func theLinkNamesANightOutOnlyWhenThereWasOne() {
    #expect(NightReasons.linkLabel(hadNightOut: true) == "View night out")
    #expect(NightReasons.linkLabel(hadNightOut: false) == "View night summary")
  }

  @Test func oneStimulantOrSeveral() {
    #expect(line(mark(["Stimulant"])) == "Stimulant taken late")
    #expect(line(mark(caffeine: true)) == "Stimulant taken late")
    #expect(line(mark(nicotine: 1)) == "Stimulant taken late")
    #expect(line(mark(["Stimulant"], caffeine: true)) == "Stimulants taken late")
    #expect(line(mark(caffeine: true, nicotine: 2)) == "Stimulants taken late")
    // Alcohol plays no part.
    #expect(line(mark(alcoholG: 24)) == nil)
    #expect(line(mark(["Stimulant"], alcoholG: 24)) == "Stimulant taken late")
  }

  @Test func aSleepAidOnlyUnderHalfTheNights() {
    #expect(line(afterAid(late: 29, mark(aids: ["Melatonin"]))) == "Sleep aid taken")
    #expect(line(afterAid(late: 0, mark(aids: ["melatonin"]))) == "Sleep aid taken")
    // On half the nights: no line.
    #expect(line(afterAid(late: 30, mark(aids: ["Melatonin"]))) == nil)
    #expect(line(afterAid(late: 60, mark(aids: ["Melatonin"]))) == nil)
    // Fewer nights recorded: half of those there are (4 of 8 is half, 3 isn't).
    #expect(line(afterAid(late: 4, before: 8, mark(aids: ["Melatonin"]))) == nil)
    #expect(line(afterAid(late: 3, before: 8, mark(aids: ["Melatonin"]))) == "Sleep aid taken")
    // The first night with sleep: nothing to compare with, so it shows.
    #expect(line(afterAid(late: 0, before: 0, mark(aids: ["Melatonin"]))) == "Sleep aid taken")
  }

  @Test func aFrequentAidWithAStimulantIsJustTheStimulant() {
    #expect(line(afterAid(late: 45, mark(["Stimulant"], aids: ["Melatonin"]))) == "Stimulant taken late")
    #expect(line(afterAid(late: 45, mark(aids: ["Melatonin"], caffeine: true, nicotine: 1))) == "Stimulants taken late")
  }

  @Test func bothAStimulantAndARareAid() {
    #expect(line(afterAid(late: 5, mark(["Stimulant"], aids: ["Melatonin"]))) == "Sleep may be affected")
    #expect(line(mark(aids: ["Melatonin"], caffeine: true)) == "Sleep may be affected")
  }

  @Test func whatWasTakenDuringANightOutGoesWithIt() {
    let out = NightInfo(
      row: NightRow(
        id: "n1", day: "2026-11-24", startedAt: "2026-11-24T20:00:00Z", endedAt: nil, resumedAt: nil,
        endAt: "2026-11-25T01:30:00Z", endSource: "sleep", confirmedAt: nil, noSleep: false),
      end: NightEnd(at: "2026-11-25T01:30:00Z", source: "sleep"), logs: [], sleepOnset: nil)
    let onset = parseMs("2026-11-25T01:30:00Z")!
    let unit = SleepUnit(
      day: "2026-11-24", sleep: nil, nightsOut: [out], onset: onset, from: onset - 24 * Stats.hourMs, to: onset, noSleep: false,
      waiting: false)
    let m = mark(["Stimulant"], aids: ["Melatonin"], caffeine: true, nicotine: 3)
    let at = { (iso: String) in parseMs(iso)! }
    let split = NightReasons.split(
      m, unit: unit,
      lastAt: [
        "nicotine": at("2026-11-24T23:00:00Z"), "caffeine": at("2026-11-24T20:00:00Z"),
        "item:stimulant": at("2026-11-24T14:00:00Z"), "item:melatonin": at("2026-11-25T01:00:00Z"),
      ])
    #expect(split.counted.map(\.name) == ["Stimulant"])
    #expect(split.nightOut.map(\.name) == ["nicotine", "caffeine", "Melatonin"])
    #expect(NightReasons.line(split.counted, frequentAids: []) == "Stimulant taken late")
    // All of it during the night out: no line (the night out still shows the card).
    let all = NightReasons.split(mark(nicotine: 3), unit: unit, lastAt: ["nicotine": at("2026-11-24T23:00:00Z")])
    #expect(all.counted.isEmpty && NightReasons.line(all.counted, frequentAids: []) == nil)
    #expect(NightReasons.shows(unit))

    // From the summary's own logs: the night summary's names.
    let summary = NightSummary(
      day: unit.day, unit: unit, mark: mark(["Stimulant"], nicotine: 3, alcoholG: 24),
      inputs: NightInputs(
        alcohol: nil,
        nicotine: NicotineInputs(units: 3, byUnit: [], mg: nil, lastAt: "2026-11-24T23:00:00Z", lastToSleepMin: nil), caffeine: nil,
        items: [
          TakenSupplement(
            key: "stimulant", name: "Stimulant", doses: 1, strength: nil, lastAt: "2026-11-24T14:00:00Z",
            lastToSleepMin: nil)
        ]), outcomes: nil, nextDay: nil, session: nil)
    #expect(NightReasons.line(summary) == "Stimulant taken late")
    let names = NightReasons.names(summary)
    #expect(names.marked == "alcohol (2 drinks) and Stimulant" && names.nightOut == "nicotine")
  }

  @Test func noLineMeansNoCard() {
    let today = "2026-03-02"
    func card(_ m: NightMark?) -> SleepUnit? {
      let n = Night(day: today, source: .oura, onset: "2026-03-01T22:00:00Z", asleepS: 27_000, hrv: 50, mark: m)
      return NightSummaries.morningUnit(NightSummaries.sleepUnits([n], []), today: today, foodToday: today)
    }
    #expect(card(afterAid(late: 30, mark(aids: ["Melatonin"]))) == nil)
    #expect(card(afterAid(late: 29, mark(aids: ["Melatonin"]))) != nil)
    #expect(card(mark(["Stimulant"])) != nil)
    // Drinks show the card without a line.
    #expect(card(mark(alcoholG: 24)) != nil)
    #expect(card(nil) == nil)
    // Recent nights follow the card.
    let frequent = Night(
      day: today, source: .oura, onset: "2026-03-01T22:00:00Z", asleepS: 27_000, hrv: 50,
      mark: afterAid(late: 30, mark(aids: ["Melatonin"])))
    #expect(NightSummaries.recent(NightSummaries.sleepUnits([frequent], []), fromDay: "2026-01-01").isEmpty)
  }

  @Test func theEditCardCountsTheLastSixtyRecordedNights() {
    let late = mark(["Stimulant"])
    // 70 nights: late on the first 10 (outside the 60) and 2 of the last 60.
    let nights = (0..<70).map { night($0, $0 < 10 || $0 == 50 || $0 == 69 ? late : nil) }
    #expect(NightReasons.lateNights("stimulant ", nights) == (late: 2, of: 60))
    #expect(NightReasons.lateNights("Melatonin", nights) == (late: 0, of: 60))
    // Fewer recorded: those there are; a day without sleep isn't one.
    let few = (0..<12).map { night($0, $0 < 3 ? late : nil) } + [Night(day: "2026-02-01", source: .oura)]
    #expect(NightReasons.lateNights("Stimulant", few) == (late: 3, of: 12))
  }

  @Test func theEditCardsLine() {
    #expect(
      NightReasons.patternLine(late: 2, of: 60) == "Late on 2 of your last 60 nights: those nights are left out of your normals.")
    #expect(
      NightReasons.patternLine(late: 20, of: 60) == "Late on 20 of your last 60 nights: that is your normal, so those nights stay in.")
    #expect(
      NightReasons.patternLine(late: 15, of: 60) == "Late on 15 of your last 60 nights: those nights are left out of your normals.")
    #expect(
      NightReasons.patternLine(late: 16, of: 60) == "Late on 16 of your last 60 nights: that is your normal, so those nights stay in.")
    #expect(
      NightReasons.patternLine(late: 2, of: 12) == "Late on 2 of your last 12 nights: those nights are left out of your normals.")
    #expect(NightReasons.patternLine(late: 0, of: 60) == nil)
    #expect(NightReasons.patternLine(late: 0, of: 0) == nil)
  }
}
