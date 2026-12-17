// Alcohol during sleep (2026-11-21): the load against the plan's worked
// formula, the window, the first trend weight, the fit's gating, the
// clearance verdict and the none-left / some-left count. Specimen only, so no
// web fixture.
import Foundation
import Testing

@testable import HealthCore

private let onset = parseMs("2026-11-01T22:00:00Z")!
private let male80 = Bac.Body(sex: .male, weightKg: 80)

private func close(_ a: Double?, _ b: Double, _ tol: Double = 1e-9) -> Bool { a.map { abs($0 - b) < tol } ?? false }

private func night(_ i: Int, grams: Double, loads: [Double]?, hrv: Double) -> DoseNight {
  DoseNight(
    day: FoodDay.addDays("2026-09-01", i), source: .oura, bedtimeMin: Double(i % 3) * 20, alcoholG: grams, nicotine: 0,
    caffeineLeftMg: 0, caffeineDoses: [], lengthMin: grams > 0 ? 60 : nil, nightOut: false, supplements: [:],
    outcomes: [.hrv: hrv], alcoholLoads: loads)
}

/// 12 clean nights and 10 with alcohol whose HRV falls with the load more than with the drinks.
private func nights(scale: (Double) -> [Double] = { [$0 * 1.6, $0, $0 * 0.6] }) -> [DoseNight] {
  let noise: [Double] = [1, -1, 2, -2, 0, 1.5, -1.5, 0.5, -0.5, 1, -1, 0]
  let loads: [Double] = [0, 0.2, 0.5, 0.8, 0.1, 0.6, 0, 0.9, 0.3, 0.4]
  let clean = noise.enumerated().map { night($0.offset, grams: 0, loads: [0, 0, 0], hrv: $0.element) }
  let drinking = loads.enumerated().map { i, l in
    let g = 12 * Double(1 + i % 3)
    return night(20 + i, grams: g, loads: scale(l), hrv: -12 * l - Alcohol.standardDrinks(g) + noise[i])
  }
  return clean + drinking
}

private func fit(_ estimate: Double, _ low: Double, _ high: Double) -> DoseFit {
  DoseFit(
    n: 10, effect: Interval95(estimate: estimate, low: low, high: high), dataShare: 0.5, adjustedFor: [], points: [], line: [])
}

@Suite struct AlcoholSleepTests {
  @Test func oneDrinkAtOnsetMatchesTheWorkedFormula() {
    // D ‰ taken up over h hours: the peak D − hk, then down at k.
    let d = 14 / (Bac.r(male80) * 80)
    let k = Bac.eliminationPerHour
    let h = Bac.absorbMin / 60
    func load(_ k: Double) -> Double {
      let peak = d - h * k
      return h * peak / 2 + peak * peak / (2 * k)
    }
    let peak = d - h * k
    let out = Bac.duringSleep(
      [Bac.Drink(at: onset, grams: 14)], from: onset, to: onset + 6 * Stats.hourMs, body: male80)
    #expect(close(out?.load, load(k)))
    // From 0.05 ‰: reached on the way up at 0.05 ÷ (D/h − k) h, left on the way down.
    let hours = h + (peak - 0.05) / k - 0.05 / (d / h - k)
    #expect(close(out?.hours, hours))
    // Halving the rate more than doubles the load: the peak rises too.
    let slow = Bac.duringSleep(
      [Bac.Drink(at: onset, grams: 14)], from: onset, to: onset + 6 * Stats.hourMs, body: male80, eliminationPerHour: k / 2)
    #expect(close(slow?.load, load(k / 2)))
    #expect(slow!.load > 2 * out!.load)
  }

  @Test func goneBeforeBedIsZeroAndTheWindowCutsTheCurve() {
    let early = Bac.duringSleep(
      [Bac.Drink(at: onset - 3 * Stats.hourMs, grams: 14)], from: onset, to: onset + 6 * Stats.hourMs, body: male80)
    #expect(early == Bac.Asleep(load: 0, hours: 0))
    #expect(Bac.duringSleep([], from: onset, to: onset + Stats.hourMs, body: male80) == Bac.Asleep(load: 0, hours: 0))
    #expect(Bac.duringSleep([], from: onset, to: onset, body: male80) == nil)
    #expect(Bac.duringSleep([], from: onset, to: onset + 1, body: Bac.Body(sex: .male, weightKg: 0)) == nil)

    // A drink 1 h before onset: the window starts at onset, so only the falling part counts.
    let d = 14 / (Bac.r(male80) * 80)
    let k = Bac.eliminationPerHour
    let atOnset = d - k  // taken up and cleared for the whole hour (absorbMin < 60)
    let before = Bac.duringSleep(
      [Bac.Drink(at: onset - Stats.hourMs, grams: 14)], from: onset, to: onset + 6 * Stats.hourMs, body: male80)
    #expect(close(before?.load, atOnset * atOnset / (2 * k)))
    // Its value at onset is the BAC row's (steady elimination, no zero in between).
    #expect(close(Bac.at([Bac.Drink(at: onset - Stats.hourMs, grams: 14)], onset, body: male80), atOnset))

    // Waking 30 min after onset ends the window there.
    let short = Bac.duringSleep(
      [Bac.Drink(at: onset - Stats.hourMs, grams: 14)], from: onset, to: onset + 0.5 * Stats.hourMs, body: male80)
    #expect(close(short?.load, (atOnset + atOnset - 0.5 * k) / 2 * 0.5))
  }

  @Test func theWindowIsTheFirstSixHoursUntilWaking() {
    func sleep(end: Double?, asleepH: Double?) -> Night {
      Night(
        day: "2026-11-02", source: .oura, bedtimeEnd: end.map { isoString(ms: $0) }, asleepS: asleepH.map { $0 * 3600 })
    }
    let h = Stats.hourMs
    #expect(AlcoholSleep.window(onset: onset, sleep: sleep(end: onset + 8 * h, asleepH: 7))! == (onset, onset + 6 * h))
    #expect(AlcoholSleep.window(onset: onset, sleep: sleep(end: onset + 4 * h, asleepH: 7))! == (onset, onset + 4 * h))
    #expect(AlcoholSleep.window(onset: onset, sleep: sleep(end: nil, asleepH: 5))! == (onset, onset + 5 * h))
    #expect(AlcoholSleep.window(onset: onset, sleep: sleep(end: nil, asleepH: nil)) == nil)
    #expect(AlcoholSleep.window(onset: nil, sleep: sleep(end: onset + 8 * h, asleepH: 7)) == nil)

    let drinks = [Bac.Drink(at: onset, grams: 24)]
    let w = AlcoholSleep.window(onset: onset, sleep: sleep(end: onset + 8 * h, asleepH: 7))
    let s = AlcoholSleep.inputs(drinks, window: w, body: male80)!
    #expect(s.loads.count == 3 && s.loads[0] > s.loads[1] && s.loads[1] > s.loads[2] && s.load == s.loads[1])
    #expect(AlcoholSleep.inputs(drinks, window: w, body: nil) == nil)
  }

  @Test func theFirstTrendWeightBeforeTheFirstWeighIn() {
    let points = [
      TrendPoint(date: "2026-10-05", kg: 80, trend: 80), TrendPoint(date: "2026-10-10", kg: 78, trend: 79.5),
      TrendPoint(date: "2026-10-20", kg: 77, trend: 79),
    ]
    #expect(Bac.trendWeight(points, "2026-10-01") == 80)
    #expect(Bac.trendWeight(points, "2026-10-10") == 79.5)
    #expect(Bac.trendWeight(points, "2026-10-19") == 79.5)
    #expect(Bac.trendWeight(points, "2026-12-01") == 79)
    #expect(Bac.trendWeight([], "2026-10-10") == nil)
  }

  @Test func theLoadJoinsTheFitOnlyWhenEveryNightHasOne() {
    let all = nights()
    let r = Dose.response(all, .alcohol, .hrv)
    guard case .regression(let drinks, _) = r.kind, let load = r.load else {
      Issue.record("Expected the fit with a load, got \(r.kind)")
      return
    }
    #expect(drinks.adjustedFor.contains("load") && load.fit.adjustedFor.contains("alcohol"))
    #expect(load.fit.effect.estimate < 0 && load.fit.effect.high < 0 && !load.clearanceUncertain)
    #expect(load.fit.points.map(\.x).max() == 0.9)

    // One night without a load: standard drinks only, as before the load.
    var missing = all
    let k = missing.firstIndex { $0.alcoholG > 0 }!
    let m = missing[k]
    missing[k] = night(20, grams: m.alcoholG, loads: nil, hrv: m.outcomes[.hrv]!)
    let none = all.map { night(Int(WeightTrend.daysBetween("2026-09-01", $0.day)), grams: $0.alcoholG, loads: nil, hrv: $0.outcomes[.hrv]!) }
    let without = Dose.response(missing, .alcohol, .hrv)
    #expect(without.load == nil && without == Dose.response(none, .alcohol, .hrv))
    guard case .regression(let plain, _) = without.kind else {
      Issue.record("Expected the fit, got \(without.kind)")
      return
    }
    #expect(!plain.adjustedFor.contains("load"))

    // Nothing left by sleep on any night: no load term.
    let gone = nights(scale: { _ in [0, 0, 0] })
    #expect(Dose.response(gone, .alcohol, .hrv).load == nil)

    // The other substances never get the load.
    #expect(Dose.response(all, .caffeine, .hrv) == Dose.response(none, .caffeine, .hrv))
  }

  @Test func theClearanceVerdict() {
    let sure = fit(-8, -12, -4)
    #expect(!AlcoholSleep.clearanceUncertain([sure, fit(-5, -9, -1), fit(-11, -15, -7)]))
    // The direction differs at one rate.
    #expect(AlcoholSleep.clearanceUncertain([sure, fit(2, -1, 5), fit(-11, -15, -7)]))
    // The range includes 0 at one rate and not the others.
    #expect(AlcoholSleep.clearanceUncertain([sure, fit(-3, -7, 1), fit(-11, -15, -7)]))
    // Including 0 at every rate in the same direction isn't a difference.
    #expect(!AlcoholSleep.clearanceUncertain([fit(-3, -7, 1), fit(-2, -6, 2), fit(-4, -8, 0.5)]))
    // A rate with no fit (nothing left at it): uncertain.
    #expect(AlcoholSleep.clearanceUncertain([sure, nil, fit(-11, -15, -7)]))

    // Through the fit: at 0.20 ‰ an hour no night has alcohol left.
    let r = Dose.response(nights(scale: { [$0 * 1.6, $0, 0] }), .alcohol, .hrv)
    #expect(r.load?.clearanceUncertain == true)
  }

  @Test func noneLeftBySleepAndSomeLeft() {
    let all = nights()
    // Loads 0 on 2 of the 10 drinking nights.
    #expect(AlcoholSleep.sleepLeft(all) == Confounding.SleepLeft(none: 2, some: 8))
    #expect(AlcoholSleep.sleepLeft(all)?.tooFew == true)
    #expect(Dose.confounding(all).sleepLeft == Confounding.SleepLeft(none: 2, some: 8))
    // A night under 10 g doesn't count; one without a load hides the line.
    #expect(AlcoholSleep.sleepLeft(all + [night(60, grams: 6, loads: nil, hrv: 0)])?.some == 8)
    #expect(AlcoholSleep.sleepLeft(all + [night(60, grams: 24, loads: nil, hrv: 0)]) == nil)
    #expect(AlcoholSleep.sleepLeft(all.filter { $0.alcoholG == 0 }) == nil)
  }
}
