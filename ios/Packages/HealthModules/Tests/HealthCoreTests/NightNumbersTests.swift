// The audit's wrong numbers, step B (2026-12-06): a picked time across a
// clock change, the late-caffeine line's mg and the half-life the night
// summary and the export name. Expected values worked by hand in
// docs/decisions.md "Audit fixes, wrong numbers step B".
import Foundation
import Testing

@testable import HealthCore

private func night(_ i: Int, caffeineLeft: Double, supplement: Bool) -> DoseNight {
  DoseNight(
    day: FoodDay.addDays("2026-10-01", i), source: .oura, bedtimeMin: -30, alcoholG: 0, nicotine: 0, caffeineLeftMg: caffeineLeft,
    caffeineDoses: [], lengthMin: nil, nightOut: false, supplements: supplement ? ["zinc": 60] : [:], outcomes: [.hrv: 0])
}

@Suite struct NightNumbersTests {
  @Test func aPickedTimeIsYesterdaysClockAcrossAClockChange() {
    // 2026-03-29 08:00 EEST, the morning the clocks went forward: 23:40 EET on the 28th.
    #expect(NightsOut.instantAtClock("23:40", now: 1_774_760_400_000) == 1_774_734_000_000)
    // 2026-10-25 01:00 and 00:00 EEST, before the clocks go back: 23:40 EEST on the 24th.
    #expect(NightsOut.instantAtClock("23:40", now: 1_792_879_200_000) == 1_792_874_400_000)
    #expect(NightsOut.instantAtClock("23:40", now: 1_792_875_600_000) == 1_792_874_400_000)
    // The minute's grace stays: 08:01 at 08:00 is today's.
    #expect(NightsOut.instantAtClock("08:01", now: 1_774_760_400_000) == 1_774_760_460_000)
  }

  @Test func lateCaffeineCountsAndNamesTheLevelsLine() {
    let nights = [60.0, 80, 120].enumerated().map { night($0.offset, caffeineLeft: $0.element, supplement: true) }
    let cases: [(CaffeineLevel, Double, Int)] = [(.liberal, 100, 1), (.normal, 75, 2), (.conservative, 50, 3)]
    for (level, mg, late) in cases {
      let c = SupplementResponse.confounding(nights, key: "zinc", .phone(level))
      #expect(c.lateCaffeineMg == mg && c.lateCaffeineWith == late && c.withN == 3, "\(level)")
    }
  }

  @Test func theNightAndTheExportNameTheHalfLifeInUse() {
    let onset = parseMs("2026-11-20T21:00:00Z")!
    let unit = SleepUnit(
      day: "2026-11-20", sleep: nil, nightsOut: [], onset: onset, from: onset - 24 * Stats.hourMs, to: onset, noSleep: false,
      waiting: false)
    let coffee = IntakeLog(
      substance: "caffeine", dose: 1, content: [Micro(key: "caffeine", name: "Caffeine", unit: "mg", amount: 100)],
      takenAt: "2026-11-20T15:00:00Z")
    func inputs(_ h: Double) -> CaffeineInputs? {
      NightSummaries.nightInputs(
        unit: unit, foods: [], intake: [coffee], allFoods: [], allIntake: [coffee], body: nil, halfLifeH: h
      ).caffeine
    }
    let six = inputs(6)
    #expect(six?.leftAtOnsetMg.map { abs($0 - 50) < 1e-9 } == true && six?.halfLifeH == 6)
    // At 4 h: 100 × 0.5^1.5 = 35.4.
    #expect(inputs(4)?.leftAtOnsetMg.map { abs($0 - 35.355339) < 1e-6 } == true)
    let note = Export.notes(caffeineHalfLifeH: 6).first { $0.contains("caffeine_left_at_sleep_onset_mg") }
    #expect(note?.contains("uses your caffeine half-life, 6 h (Settings → Substances), over the 24 h before onset") == true)
  }
}
