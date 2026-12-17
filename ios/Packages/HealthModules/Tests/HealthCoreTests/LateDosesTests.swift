// The one rule for late (late doses plan, 2026-11-25). Expected values are
// hand calculations (decisions.md), not the code's: 100 mg with an 8 h
// half-life, asleep 23:30, leaves 100 × 0.5^(15.5/8) = 26.11 mg from 08:00,
// 100 × 0.5^(9/8) = 45.85 mg from 14:30, 71.96 mg from both; 150 mg of
// caffeine 4 h before sleep leaves 75 mg.
import Foundation
import Testing

@testable import HealthCore

private let onset = parseMs("2026-11-25T23:30:00Z")!

private func item(
  _ at: String, _ name: String = "Stimulant", hours: Double = 9, halfLife: Double? = 8, effect: SleepEffect = .negative,
  doses: Double = 1
) -> Exposure {
  Exposure(
    at: at, alcoholG: 0, drinks: 0, nicotine: 0, substance: name, hours: hours, doses: doses, halfLifeHours: halfLife,
    effect: effect)
}

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.005 }

/// Caffeine logged `hoursBefore` the 23:30 onset.
private func coffee(_ mg: Double, _ hoursBefore: Double) -> Exposure {
  Exposure(at: isoString(ms: onset - hoursBefore * Stats.hourMs), alcoholG: 0, drinks: 0, nicotine: 0, caffeineMg: mg)
}

private func night(_ i: Int, _ mark: NightMark?) -> Night {
  let day = FoodDay.addDays("2026-01-01", i)
  return Night(day: day, source: .oura, onset: "\(FoodDay.addDays(day, -1))T22:00:00Z", asleepS: 27_000, hrv: 50, mark: mark)
}

private let stimulant = NightMark(alcoholG: 0, drinks: 0, nicotine: 0, substances: ["Stimulant"])
private let aid = NightMark(alcoholG: 0, drinks: 0, nicotine: 0, aids: ["Melatonin"])

@Suite struct LateDosesTests {
  @Test func whatIsLeftAtSleepMatchesTheHandCalculation() {
    let morning = (hoursBefore: 15.5, doses: 1.0)
    let afternoon = (hoursBefore: 9.0, doses: 1.0)
    #expect(near(100 * LateDoses.leftDoses([morning], halfLifeHours: 8), 26.107))
    #expect(near(100 * LateDoses.leftDoses([afternoon], halfLifeHours: 8), 45.850))
    #expect(near(100 * LateDoses.leftDoses([morning, afternoon], halfLifeHours: 8), 71.957))
    // 9 h typed: the line is one dose at 9 h (45.85 mg).
    #expect(!LateDoses.isLate([morning], hours: 9, halfLifeHours: 8))
    #expect(LateDoses.isLate([morning, afternoon], hours: 9, halfLifeHours: 8))
    #expect(LateDoses.isLate([afternoon], hours: 9, halfLifeHours: 8))
  }

  @Test func oneDoseIsLateExactlyWithinTheHoursWithOrWithoutAHalfLife() {
    for halfLife in [nil, 8.0, 1.0] {
      #expect(LateDoses.isLate([(hoursBefore: 9, doses: 1)], hours: 9, halfLifeHours: halfLife))
      #expect(!LateDoses.isLate([(hoursBefore: 9.01, doses: 1)], hours: 9, halfLifeHours: halfLife))
    }
    // Two doses at once count double with a half-life, not without.
    #expect(LateDoses.isLate([(hoursBefore: 12, doses: 2)], hours: 9, halfLifeHours: 8))
    #expect(!LateDoses.isLate([(hoursBefore: 12, doses: 2)], hours: 9, halfLifeHours: nil))
  }

  @Test func theMarkUsesTheHalfLifeAndTheEffect() {
    #expect(Marks.at(onset, [item("2026-11-25T08:00:00Z")]) == nil)
    let both = Marks.at(onset, [item("2026-11-25T08:00:00Z"), item("2026-11-25T14:30:00Z", "stimulant")])
    #expect(both?.substances == ["stimulant"] && both?.aids == [])
    // Yesterday's dose counts back 5 half-lives (40 h), so it adds to today's:
    // 0.033 + 0.430 (9.75 h before) reaches the line 0.459, 0.430 alone doesn't.
    #expect(Marks.at(onset, [item("2026-11-24T08:00:00Z"), item("2026-11-25T13:45:00Z")]) != nil)
    #expect(Marks.at(onset, [item("2026-11-25T13:45:00Z")]) == nil)

    let melatonin = Marks.at(onset, [item("2026-11-25T22:30:00Z", "Melatonin", hours: 2, halfLife: nil, effect: .positive)])
    #expect(melatonin?.aids == ["Melatonin"] && melatonin?.substances == [])
    #expect(melatonin.map(Marks.text) == "" && melatonin.map(LateDoses.hasNegative) == false)
  }

  @Test func caffeineIsLateFromTheNightLevel() {
    let normal = LateDoses.Caffeine(halfLifeH: CaffeineClearance.halfLifeHours, nightMg: CaffeineLevel.normal.nightMg)
    // Doses under 107 mg, so only the mg left decides: 1 h before leaves
    // mg × 0.5^0.25 (89 → 74.84, under 75; 90 → 75.68).
    let m = Marks.at(onset, [coffee(90, 1)], caffeine: normal)
    #expect(m.map { near($0.caffeineLeftMg, 75.68) } == true && m?.caffeineLate == true)
    #expect(m.map(Marks.text) == "caffeine")
    #expect(Marks.at(onset, [coffee(89, 1)], caffeine: normal) == nil)
    // Caffeine and nicotine never count as an item that affects sleep.
    #expect(m?.substances == [] && m?.aids == [])
    // 150 mg 4 h before leaves 75 mg (late on both rules); 149 mg leaves
    // 74.5, under the level, and is late as a big dose (107 mg within 8.8 h).
    #expect(Marks.at(onset, [coffee(150, 4)], caffeine: normal).map { $0.caffeineLeftMg == 75 && $0.caffeineLate } == true)
    let big = Marks.at(onset, [coffee(149, 4)], caffeine: normal)
    #expect(big?.caffeineLeftMg == 74.5 && big?.caffeineLate == true)
  }

  // The plan's hand values (decisions.md 2026-12-08), 4 h half-life, Normal
  // (75 mg late): Gardiner 2023's 217.5 mg within 13.2 h, 107 mg within 8.8 h.
  @Test func aBigDoseCloseToSleepIsLate() {
    func mark(_ doses: [Exposure]) -> NightMark? { Marks.at(onset, doses) }
    // 400 mg 12 h before: 50 mg left, late as a big dose.
    #expect(mark([coffee(400, 12)]).map { $0.caffeineLeftMg == 50 && $0.caffeineLate } == true)
    // 200 mg 12 h: 25 mg left, under both limits.
    #expect(mark([coffee(200, 12)]) == nil)
    // 110 mg 8 h: 27.5 mg left, late; 9 h: not.
    #expect(mark([coffee(110, 8)]).map { $0.caffeineLeftMg == 27.5 && $0.caffeineLate } == true)
    #expect(mark([coffee(110, 9)]) == nil)
    // 220 mg 13 h: 220 × 0.5^3.25 = 23.12 mg left, late; 13.5 h: not.
    let thirteen = mark([coffee(220, 13)])
    #expect(thirteen.map { near($0.caffeineLeftMg, 23.12) && $0.caffeineLate } == true)
    #expect(mark([coffee(220, 13.5)]) == nil)
    // Two 60 mg logs at the same time 8 h before: one 120 mg dose, 30 mg
    // left, late; one alone isn't.
    #expect(mark([coffee(60, 8), coffee(60, 8)]).map { $0.caffeineLeftMg == 30 && $0.caffeineLate } == true)
    #expect(mark([coffee(60, 8)]) == nil)
  }

  @Test func theBigDoseIsTheDoseThatMeetsALimit() {
    let same = [CaffeineDose(mg: 60, hoursBefore: 8), CaffeineDose(mg: 60, hoursBefore: 8)]
    #expect(CaffeineBigDose.of(same) == CaffeineDose(mg: 120, hoursBefore: 8))
    #expect(CaffeineBigDose.of([CaffeineDose(mg: 60, hoursBefore: 8), CaffeineDose(mg: 60, hoursBefore: 7)]) == nil)
    #expect(CaffeineBigDose.of([CaffeineDose(mg: 400, hoursBefore: 12)]) == CaffeineDose(mg: 400, hoursBefore: 12))
    #expect(CaffeineBigDose.of([CaffeineDose(mg: 110, hoursBefore: 9), CaffeineDose(mg: 200, hoursBefore: 12)]) == nil)
    #expect(CaffeineBigDose.of([]) == nil)
  }

  // The night summary carries the big dose; two 60 mg items in one meal
  // 8 h before sleep are one 120 mg dose.
  @Test func theNightSummaryNamesTheBigDose() {
    let unit = SleepUnit(
      day: "2026-11-25", sleep: nil, nightsOut: [], onset: onset, from: onset - 24 * Stats.hourMs, to: onset, noSleep: false,
      waiting: false)
    func espresso() -> FoodLog.Item {
      FoodLog.Item(grams: 100, unit: "g", abv: nil, serving: nil, micros: [Micro(key: "caffeine", name: "Caffeine", unit: "mg", amount: 60)])
    }
    func inputs(_ foods: [FoodLog]) -> CaffeineInputs? {
      NightSummaries.nightInputs(unit: unit, foods: foods, intake: [], allFoods: foods, allIntake: [], body: nil).caffeine
    }
    let two = FoodLog(day: "2026-11-25", eatenAt: "2026-11-25T15:30:00Z", items: [espresso(), espresso()])
    #expect(inputs([two])?.bigDose == CaffeineDose(mg: 120, hoursBefore: 8))
    let one = FoodLog(day: "2026-11-25", eatenAt: "2026-11-25T15:30:00Z", items: [espresso()])
    #expect(inputs([one])?.bigDose == nil && inputs([one]) != nil)
  }

  @Test func nicotineUsesItsProductsHours() {
    let pouch = Exposure(at: "2026-11-25T15:30:00Z", alcoholG: 0, drinks: 0, nicotine: 1, hours: 9)
    #expect(Marks.at(onset, [pouch])?.nicotine == 1)
    // 8 h before: outside the default 6 h.
    #expect(Marks.at(onset, [Exposure(at: "2026-11-25T15:30:00Z", alcoholG: 0, drinks: 0, nicotine: 1)]) == nil)
  }

  @Test func eachSubstanceIsLeftOutUnlessItIsThePattern() {
    // 20 nights: late caffeine on 8 (over 1 in 4: the pattern), alcohol on 2.
    let coffee = NightMark(alcoholG: 0, drinks: 0, nicotine: 0, caffeineLeftMg: 80, caffeineLate: true)
    let beer = NightMark(alcoholG: 24, drinks: 2, nicotine: 0)
    let marks = Array(repeating: coffee, count: 8) + [beer, beer] + Array(repeating: nil, count: 10)
    #expect(Marks.withoutMarked(marks) { $0 }.count == 18)
  }

  @Test func theFlagCountsTheSixtyRecordedNightsBefore() {
    func last(late: Int, before: Int = 60, _ mark: NightMark = stimulant, others: NightMark = stimulant) -> Night {
      let nights = (0..<before).map { night($0, $0 < late ? others : nil) } + [night(before, mark)]
      return LateDoses.withPatterns(nights).last!
    }
    // 15 of 60 isn't over 1 in 4: the night leaves; 16 is, so it stays.
    #expect(!NightOutcomes.inNormal(last(late: 15)))
    #expect(NightOutcomes.inNormal(last(late: 16)))
    // Older nights than the 60 don't count.
    let old = (0..<20).map { night($0, stimulant) } + (20..<80).map { night($0, nil) } + [night(80, stimulant)]
    #expect(!NightOutcomes.inNormal(LateDoses.withPatterns(old).last!))
    // A rare aid with a pattern stimulant: the aid isn't the pattern, so the night leaves.
    let both = NightMark(alcoholG: 0, drinks: 0, nicotine: 0, substances: ["Stimulant"], aids: ["Melatonin"])
    #expect(!NightOutcomes.inNormal(last(late: 20, both)))
    // Fewer than 60 recorded: those there are (3 of 8 is over 1 in 4, 2 isn't).
    #expect(NightOutcomes.inNormal(last(late: 3, before: 8)))
    #expect(!NightOutcomes.inNormal(last(late: 2, before: 8)))
    // A day without sleep isn't a recorded night: 2 of 7 (counted as 8, it would leave).
    var nights = (0..<7).map { night($0, $0 < 2 ? stimulant : nil) } + [night(7, stimulant)]
    nights.insert(Night(day: "2025-12-01", source: .oura), at: 0)
    #expect(NightOutcomes.inNormal(LateDoses.withPatterns(nights).last!))
  }

  @Test func readersFollowTheFlag() {
    var stays = night(10, stimulant)
    stays.mark!.pattern = true
    let leaves = night(11, stimulant)
    #expect(Marks.markedEvenings([stays, leaves], nightsOut: []) == [FoodDay.addDays(leaves.day, -1)])
    let units = NightSummaries.sleepUnits([stays, leaves], [])
    #expect(NightSummaries.unusualDays(units) == [FoodDay.addDays(leaves.day, -1), leaves.day])
  }

  @Test func aSleepAidAloneGetsNoLowHrvNote() {
    func status(_ m: NightMark) -> HrvStatus {
      HrvStatus(
        baselineMs: 50, rolling7Ms: 50, baselineSdLn: 0.1, trend: .normal, lastZ: -2, acuteLow: false, lastMark: m,
        markedLeftOut: 1)
    }
    #expect(Readiness.note(status(aid)).markedLow == nil)
    #expect(Readiness.note(status(stimulant)).markedLow == stimulant)
  }

  @Test func affectsSleepComesFromTheMarksItems() {
    let m = NightMark(
      alcoholG: 0, drinks: 0, nicotine: 2, substances: ["Stimulant"], caffeineLeftMg: 90, caffeineLate: true,
      aids: ["Melatonin "])
    let n = night(5, m)
    let rows = DoseNights.build(
      nights: [n], nightsOut: [], steps: [:], kcal: [:], foods: [], intake: [], since: "2025-01-01", today: "2026-02-01",
      foodToday: "2026-02-01")
    #expect(rows.first?.affectsSleep == ["stimulant", "melatonin"])
  }

  @Test func theStatusLineTime() {
    let bed = parseMs("2026-11-25T23:30:00Z")!
    #expect(LateDoses.status(bedtime: bed, hours: 9, halfLifeHours: 8, taken: []) == .from(parseMs("2026-11-25T14:30:00Z")!))
    // Yesterday's 08:00 dose leaves 0.5^(39.5/8) = 0.033 of a dose; one more reaches
    // the line 0.459 from 8 × log2(1 / (0.4585 − 0.0326)) = 9.85 h before bed: in 13:38.
    let yesterday = (at: parseMs("2026-11-24T08:00:00Z")!, doses: 1.0)
    guard case .from(let t) = LateDoses.status(bedtime: bed, hours: 9, halfLifeHours: 8, taken: [yesterday]) else {
      Issue.record("not late yet")
      return
    }
    #expect(t >= parseMs("2026-11-25T13:38:00Z")! && t < parseMs("2026-11-25T13:39:00Z")!)
    #expect(LateDoses.status(bedtime: bed, hours: 9, halfLifeHours: nil, taken: [yesterday]) == .from(parseMs("2026-11-25T14:30:00Z")!))
    let afternoon = (at: parseMs("2026-11-25T15:00:00Z")!, doses: 1.0)
    #expect(LateDoses.status(bedtime: bed, hours: 9, halfLifeHours: nil, taken: [afternoon]) == .tonight)
    #expect(LateDoses.status(bedtime: bed, hours: 9, halfLifeHours: 8, taken: [afternoon]) == .tonight)
  }

  @Test func tonightsBedtimeIsTheUsualClockTimeInTheNightAfterTheFoodDay() {
    #expect(LateDoses.tonightBedtime(foodDay: "2026-11-25", bedMinutes: -30) == FoodDay.zonedToUtcMs("2026-11-25", 23, 30))
    #expect(LateDoses.tonightBedtime(foodDay: "2026-11-25", bedMinutes: 30) == FoodDay.zonedToUtcMs("2026-11-26", 0, 30))
    // A mean bedtime keeps its seconds: 23:30:30.
    #expect(LateDoses.tonightBedtime(foodDay: "2026-11-25", bedMinutes: -29.5) == FoodDay.zonedToUtcMs("2026-11-25", 23, 30) + 30_000)
  }

  // The plan's hand values in Helsinki time: asleep 23:30, 9 h, 8 h
  // half-life: from 14:30; yesterday's 08:00 dose moves it to 13:38 (13:38:52),
  // shown rounded down to the half hour: 13:30 (substances tab plan step A).
  @Test func theStatusLine() {
    let bed = LateDoses.tonightBedtime(foodDay: "2026-11-25", bedMinutes: -30)
    let item = LateDoses.Item(hours: 9, halfLifeHours: 8, effect: .negative)
    #expect(LateDoses.statusLine(bedtime: bed, item: item, taken: []) == "late from 14:30")
    let yesterday = (at: FoodDay.zonedToUtcMs("2026-11-24", 8, 0), doses: 1.0)
    #expect(LateDoses.statusLine(bedtime: bed, item: item, taken: [yesterday]) == "late from 13:30")
    #expect(LateDoses.statusLine(bedtime: nil, item: item, taken: []) == nil)
    let afternoon = (at: FoodDay.zonedToUtcMs("2026-11-25", 15, 0), doses: 1.0)
    // Tonight already late: the same words, at one dose's time with nothing
    // taken: 23:30 − 9 h = 14:30; with 9.25 h, 14:15, shown 14:00.
    #expect(LateDoses.statusLine(bedtime: bed, item: item, taken: [afternoon]) == "late from 14:30")
    let longer = LateDoses.Item(hours: 9.25, halfLifeHours: 8, effect: .negative)
    #expect(LateDoses.statusLine(bedtime: bed, item: longer, taken: [afternoon]) == "late from 14:00")
  }

  // The plan's hand values, on the food day's (Helsinki) clock.
  @Test func theShownTimeIsRoundedDownToTheHalfHour() {
    func floor(_ day: String, _ h: Int, _ m: Int) -> Double { LateDoses.halfHourFloor(FoodDay.zonedToUtcMs(day, h, m)) }
    // Made-up times (decisions.md 2026-12-17, the hand values).
    #expect(floor("2026-11-25", 17, 52) == FoodDay.zonedToUtcMs("2026-11-25", 17, 30))
    #expect(floor("2026-11-25", 17, 30) == FoodDay.zonedToUtcMs("2026-11-25", 17, 30))
    #expect(floor("2026-11-25", 17, 29) == FoodDay.zonedToUtcMs("2026-11-25", 17, 0))
    #expect(floor("2026-11-26", 0, 10) == FoodDay.zonedToUtcMs("2026-11-26", 0, 0))
    // Seconds go too: 17:59:59 → 17:30.
    #expect(LateDoses.halfHourFloor(FoodDay.zonedToUtcMs("2026-11-25", 17, 59) + 59_000) == FoodDay.zonedToUtcMs("2026-11-25", 17, 30))
    // A zone 45 min off UTC (Kathmandu +05:45) floors on its own clock: 17:52 → 17:30.
    let ktm = TimeZone(identifier: "Asia/Kathmandu")!
    let t = FoodDay.zonedToUtcMs("2026-11-25", 17, 52, timeZone: ktm)
    #expect(LateDoses.halfHourFloor(t, timeZone: ktm) == FoodDay.zonedToUtcMs("2026-11-25", 17, 30, timeZone: ktm))
  }
}
