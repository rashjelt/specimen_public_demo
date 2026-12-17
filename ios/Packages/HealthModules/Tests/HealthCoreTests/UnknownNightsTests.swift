// The night after a day marked not logged for substances (docs/skip-day-plan.md
// step 2). The expected values are the hand-worked cases in docs/decisions.md
// ("A day marked not logged: step 2"), not the code's.
import Foundation
import Testing

@testable import HealthCore

private func doseNight(_ i: Int, grams: Double, hrv: Double) -> DoseNight {
  DoseNight(
    day: FoodDay.addDays("2026-09-01", i), source: .oura, bedtimeMin: Double(i % 3) * 20, alcoholG: grams, nicotine: 0,
    caffeineLeftMg: 0, caffeineDoses: [], lengthMin: grams > 0 ? 60 : nil, nightOut: false, supplements: [:],
    outcomes: [.hrv: hrv])
}

private func night(_ day: String, hrvLn: Double? = nil, mark: NightMark? = nil, unknown: Bool = false) -> Night {
  var n = Night(
    day: day, source: .oura, onset: "\(FoodDay.addDays(day, -1))T22:00:00Z", asleepS: 27_000, hrv: hrvLn.map(exp),
    mark: mark)
  n.unknown = unknown
  return n
}

private let stimulant = NightMark(alcoholG: 0, drinks: 0, nicotine: 0, substances: ["Stimulant"])

@Suite struct UnknownNightsTests {
  @Test func theNightAfterAMarkedDayIsUnknownAndLosesItsMark() {
    // Woke 2026-11-03 after evening 11-02 (marked); woke 11-04 after 11-03 (not).
    let nights = [night("2026-11-03", mark: stimulant), night("2026-11-04", mark: stimulant)]
    let out = UnknownNights.apply(nights, evenings: ["2026-11-02"], nightsOut: [])
    #expect(out[0].unknown && out[0].mark == nil)
    #expect(!out[1].unknown && out[1].mark == stimulant)
    #expect(!NightOutcomes.inNormal(out[0]))
  }

  @Test func aNightOutKeysTheNightByItsOwnDay() {
    // A night out started on 11-02 ended by the sleep that woke on 11-04
    // (asleep 11-03 22:00): its evening is 11-02, not 11-03.
    let out = NightInfo(
      row: NightRow(
        id: "n", day: "2026-11-02", startedAt: "2026-11-03T08:00:00Z", endedAt: nil, resumedAt: nil, endAt: nil,
        endSource: nil, confirmedAt: nil, noSleep: false),
      end: NightEnd(at: "2026-11-03T22:00:00Z", source: "sleep"), logs: [], sleepOnset: nil)
    let n = [night("2026-11-04")]
    #expect(UnknownNights.apply(n, evenings: ["2026-11-02"], nightsOut: [out])[0].unknown)
    #expect(!UnknownNights.apply(n, evenings: ["2026-11-03"], nightsOut: [out])[0].unknown)
  }

  /// 6 nights with ≥ 10 g alcohol, 6 clean, and 1 not logged with an extreme
  /// HRV: the same result as without that night; 6, 6, left out 1.
  @Test func anUnknownNightLeavesSubstancesAndSleep() {
    let noise: [Double] = [1, -1, 2, -2, 0, 1.5]
    let drinking = (0..<6).map { doseNight($0, grams: 12 * Double(1 + $0 % 3), hrv: -8 + noise[$0]) }
    let clean = (0..<6).map { doseNight(10 + $0, grams: 0, hrv: noise[5 - $0]) }
    let marked = doseNight(20, grams: 0, hrv: -60)
    let all = drinking + clean + [marked]
    let split = UnknownNights.split(all, evenings: [marked.day])
    #expect(split.leftOut == [marked.day])
    let with = Dose.response(split.known, .alcohol, .hrv, .phone(.normal))
    #expect(with == Dose.response(drinking + clean, .alcohol, .hrv, .phone(.normal)))
    #expect(with.exposed == 6 && with.clean == 6)
    // Counted as clean it would change the answer.
    #expect(Dose.response(all, .alcohol, .hrv, .phone(.normal)) != with)
  }

  /// 5 exposed and 5 clean, one clean night marked: 4 clean, under
  /// `Dose.fitNights`, so matched nights instead of the regression.
  @Test func aMarkedCleanNightCanTakeTheFitBackToMatchedNights() {
    let drinking = (0..<5).map { doseNight($0, grams: 24, hrv: Double(-5 - $0)) }
    let clean = (0..<5).map { doseNight(10 + $0, grams: 0, hrv: Double($0 % 2)) }
    let before = Dose.response(drinking + clean, .alcohol, .hrv, .phone(.normal))
    guard case .regression = before.kind else { Issue.record("expected the regression with 5 and 5"); return }
    let split = UnknownNights.split(drinking + clean, evenings: [clean[2].day])
    let after = Dose.response(split.known, .alcohol, .hrv, .phone(.normal))
    #expect(after.exposed == 5 && after.clean == 4)
    guard case .matched = after.kind else { Issue.record("expected matched nights with 4 clean"); return }
  }

  /// The HRV baseline over 15 nights, one unknown (ln 5.0) left out: the 14
  /// left are seven at ln 3.9 and seven at ln 4.1 → mean 4.0, SD √(14 × 0.01 /
  /// 13) = 0.103775.
  @Test func anUnknownNightLeavesTheHrvBaseline() throws {
    let today = "2026-03-01"
    let recent = (1...4).map { night(FoodDay.addDays(today, -$0), hrvLn: 4.0) }
    let base = (7...20).map { night(FoodDay.addDays(today, -$0), hrvLn: $0 % 2 == 0 ? 3.9 : 4.1) }
    let odd = night(FoodDay.addDays(today, -21), hrvLn: 5.0, unknown: true)
    let s = try #require(Readiness.hrvStatus(recent + base + [odd], today: today))
    #expect(abs(log(s.baselineMs) - 4.0) < 1e-9)
    #expect(abs(s.baselineSdLn - 0.103775) < 1e-6)
    #expect(s.markedLeftOut == 0)
    // Known, it would be in the baseline.
    var known = odd
    known.unknown = false
    #expect(abs(log(try #require(Readiness.hrvStatus(recent + base + [known], today: today)).baselineMs) - 4.0) > 0.01)
  }

  /// A low last night that is unknown gets no flag and no note.
  @Test func anUnknownLastNightGetsNoLowHrvFlag() throws {
    let today = "2026-03-01"
    let recent = (1...4).map { night(FoodDay.addDays(today, -$0), hrvLn: 4.0) }
    let base = (7...20).map { night(FoodDay.addDays(today, -$0), hrvLn: $0 % 2 == 0 ? 3.9 : 4.1) }
    // ln 3.5 is (3.5 − 4.0) / 0.1038 = −4.8 SD: flagged when known.
    let low = night(today, hrvLn: 3.5)
    #expect(try #require(Readiness.hrvStatus(recent + base + [low], today: today)).acuteLow)
    var unknown = low
    unknown.unknown = true
    let s = try #require(Readiness.hrvStatus(recent + base + [unknown], today: today))
    #expect(!s.acuteLow && s.lastMark == nil)
    #expect(Readiness.note(s).markedLow == nil)
  }

  /// 60 nights with a substance late on 16, then 4 of the other nights
  /// unknown → late on 16 of 56.
  @Test func unknownNightsAreInNeitherNumberOfTheEditCard() {
    let nights = (0..<60).map { i in
      night(FoodDay.addDays("2026-01-01", i), mark: i < 16 ? stimulant : nil, unknown: (20..<24).contains(i))
    }
    let n = NightReasons.lateNights("Stimulant", nights)
    #expect(n.late == 16 && n.of == 56)
  }

  /// The 1 in 4 pattern: 15 late of the 60 nights before is not over
  /// 60 × 0.25 = 15; with 4 of the others unknown it is over 56 × 0.25 = 14.
  @Test func unknownNightsAreNotCountedInThePattern() {
    func last(unknown: Bool) -> Night? {
      let nights = (0..<61).map { i in
        night(FoodDay.addDays("2026-01-01", i), mark: i < 15 || i == 60 ? stimulant : nil, unknown: unknown && (20..<24).contains(i))
      }
      return LateDoses.withPatterns(nights).last
    }
    #expect(last(unknown: false)?.mark?.pattern == false)
    #expect(last(unknown: true)?.mark?.pattern == true)
  }

  @Test func theHrvAverageLeavesUnknownNights() {
    let nights = [40.0, 50, 60, 40, 50, 60].enumerated().map { i, v in night(FoodDay.addDays("2026-03-01", i), hrvLn: log(v)) }
      + [night("2026-03-07", hrvLn: log(200), unknown: true)]
    let today = night("2026-03-08", hrvLn: log(50))
    #expect(abs((Today.hrvAverageBefore(nights, today) ?? 0) - 50) < 1e-9)
  }

  /// Today's HRV average needs 6 nights of the 14 (the sleep plan's step D,
  /// 9a; Plews 2014's 3 a week): 5 nights → none; a 6th at 70 → (40 + 50 +
  /// 60 + 40 + 50 + 70) / 6 = 310 / 6 = 51.67.
  @Test func theHrvAverageNeedsSixNights() {
    let five = [40.0, 50, 60, 40, 50].enumerated().map { i, v in night(FoodDay.addDays("2026-03-01", i), hrvLn: log(v)) }
    let today = night("2026-03-08", hrvLn: log(50))
    #expect(Today.hrvAverageBefore(five, today) == nil)
    let six = five + [night("2026-03-06", hrvLn: log(70))]
    #expect(abs((Today.hrvAverageBefore(six, today) ?? 0) - 310.0 / 6) < 1e-9)
  }

  /// Monday's review over 16–22 Nov: Mon 100 mg caffeine, Wed 200 mg, Thu
  /// marked not logged with 300 mg logged, Fri 24 g alcohol → caffeine 3
  /// days, (100 + 200 + 300) / 3 = 200 mg; 24 / 12 = 2 standard drinks on 1
  /// day; 1 day not logged.
  @Test func mondaysReviewCountsWhatWasLoggedAndTheDayNotLogged() throws {
    let byDay: [String: DaySubstances] = [
      "2026-11-16": DaySubstances(alcoholG: 0, caffeineMg: 100, nicotineUnits: 0),
      "2026-11-18": DaySubstances(alcoholG: 0, caffeineMg: 200, nicotineUnits: 0),
      "2026-11-19": DaySubstances(alcoholG: 0, caffeineMg: 300, nicotineUnits: 0),
      "2026-11-20": DaySubstances(alcoholG: 24, caffeineMg: 0, nicotineUnits: 0),
    ]
    let r = Today.weeklyReview(
      today: "2026-11-23", days: [:], goal: { _ in nil }, proteinTarget: nil, trend: [], sessions: [], runs: [],
      nights: [], hrvSource: nil, photos: nil, substances: byDay, substancesNotLogged: ["2026-11-19", "2026-11-25"])
    let c = try #require(r.caffeine)
    #expect(c.days == 3 && c.avgMg == 200)
    let a = try #require(r.alcohol)
    #expect(a.days == 1 && a.standardDrinks == 2)
    #expect(r.substancesNotLogged == 1)
  }

  /// Step 4's "N nights left out" on Substances and sleep: left-out nights
  /// 1, 10 and 20 Nov, today 28 Nov. 90 days back and since 5 Nov: 10 and 20
  /// → 2. 10 days back (after 18 Nov): 20 → 1. Since 21 Nov: 0.
  @Test func substancesAndSleepCountsTheLeftOutNightsItWouldHaveUsed() {
    let leftOut = ["2026-11-01", "2026-11-10", "2026-11-20"]
    #expect(UnknownNights.count(leftOut, today: "2026-11-28", days: 90, since: "2026-11-05") == 2)
    #expect(UnknownNights.count(leftOut, today: "2026-11-28", days: 10, since: "2026-11-05") == 1)
    #expect(UnknownNights.count(leftOut, today: "2026-11-28", days: 90, since: "2026-11-21") == 0)
  }

  /// An unknown night with nothing else to show stays off Today's card and
  /// Recent nights (2026-12-15); with a night out it shows (the readout's
  /// test in NightTests) and its line says both.
  @Test func anUnknownNightShowsOnlyWithANightOut() {
    let onset = parseMs("2026-11-25T22:00:00Z")!
    func unit(_ n: Night?, nightsOut: [NightInfo] = []) -> SleepUnit {
      SleepUnit(
        day: "2026-11-25", sleep: n, nightsOut: nightsOut, onset: onset, from: onset - 24 * Stats.hourMs, to: onset,
        noSleep: false, waiting: false)
    }
    let known = unit(night("2026-11-26"))
    #expect(!NightReasons.shows(known))
    #expect(!NightReasons.shows(unit(night("2026-11-26", unknown: true))))
    #expect(UnknownNights.recentDetail(nightOut: false, inputs: nil) == "Substances weren't logged this day.")
    #expect(
      UnknownNights.recentDetail(nightOut: true, inputs: NightInputs(alcohol: nil, nicotine: nil, caffeine: nil, items: []))
        == "Night out. Substances weren't logged this day.")
  }
}
