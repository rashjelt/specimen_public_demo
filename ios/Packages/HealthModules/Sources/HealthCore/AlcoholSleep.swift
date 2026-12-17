// Alcohol during sleep (docs/alcohol-analysis-plan.md, 2026-11-21): the
// estimated blood alcohol curve's area over the first 6 hours of sleep
// (‰ × h) and the hours at 0.05 ‰ or more, at the app's clearance rate and
// at 0.10 and 0.20 ‰ an hour for the clearance check. Insights fits it next
// to standard drinks when every analysed night has one. Derived on read,
// never stored.
import Foundation

extension Bac {
  /// The blood alcohol curve over a stretch of sleep.
  public struct Asleep: Sendable, Equatable {
    /// The curve's area, ‰ × hours.
    public let load: Double
    /// Hours at `AlcoholSleep.hoursFromPermille` or more.
    public let hours: Double
  }

  /// The trend weight on `day`, or the first one before your first weigh-in
  /// (7a: the same on Insights, the night summary and the export); nil
  /// without any weigh-in. Points ascending by date.
  public static func trendWeight(_ points: [TrendPoint], _ day: String) -> Double? {
    var lo = 0
    var hi = points.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if points[mid].date > day { hi = mid } else { lo = mid + 1 }
    }
    return (lo > 0 ? points[lo - 1] : points.first)?.trend
  }

  /// The same curve as `at` (Widmark, each drink taken up evenly over
  /// `absorbMin`, steady elimination) worked out exactly between the points
  /// where it changes slope, integrated over [from, to]. Nil without a usable
  /// weight or an empty stretch; zeros without a drink before `to`.
  public static func duringSleep(
    _ drinks: [Drink], from: Double, to: Double, body: Body, eliminationPerHour k: Double = eliminationPerHour
  ) -> Asleep? {
    guard body.weightKg > 0, to > from else { return nil }
    let list = drinks.filter { $0.grams > 0 && $0.at < to }
    guard let start = list.map(\.at).min() else { return Asleep(load: 0, hours: 0) }
    let volume = r(body) * body.weightKg
    let absorbH = absorbMin / 60
    func hours(_ t: Double) -> Double { (t - start) / Stats.hourMs }
    let a = hours(from)
    let b = hours(to)
    let starts = list.map { hours($0.at) }
    var cuts: Set<Double> = [0, a, b]
    for s in starts { cuts.formUnion([s, s + absorbH]) }
    let times = cuts.filter { $0 >= 0 && $0 <= b }.sorted()
    let threshold = AlcoholSleep.hoursFromPermille
    var bac = 0.0
    var load = 0.0
    var above = 0.0
    for (t0, t1) in zip(times, times.dropFirst()) {
      let dt = t1 - t0
      // Between two cuts each drink is either being taken up or not.
      let mid = (t0 + t1) / 2
      var up = 0.0
      for (s, d) in zip(starts, list) where s <= mid && mid < s + absorbH { up += d.grams / absorbH / volume }
      let slope = up - k
      // Falling to 0 inside the piece: it stays there (nothing left to clear).
      let span = bac + slope * dt >= 0 ? dt : bac / -slope
      let end = bac + slope * span
      if t0 >= a {
        load += (bac + end) / 2 * span
        above += timeAbove(bac, end, span, threshold)
      }
      bac = span < dt ? 0 : end
    }
    return Asleep(load: load, hours: above)
  }

  /// How long a straight line from v0 to v1 over dt hours is at `th` or more.
  static func timeAbove(_ v0: Double, _ v1: Double, _ dt: Double, _ th: Double) -> Double {
    if v0 >= th && v1 >= th { return dt }
    if v0 < th && v1 < th { return 0 }
    let f = (th - v0) / (v1 - v0)
    return v0 >= th ? f * dt : (1 - f) * dt
  }
}

/// A night's alcohol during sleep (on AlcoholInputs).
public struct SleepAlcohol: Sendable, Equatable {
  /// At the app's rate (Bac.eliminationPerHour).
  public let load: Double
  public let hours: Double
  /// The load at each of `AlcoholSleep.rates`.
  public let loads: [Double]
}

extension AlcoholInputs {
  /// ‰ × h in the first 6 h of sleep; nil without biological sex, a weight or a waking time.
  public var sleepLoad: Double? { sleep?.load }
  /// Hours at 0.05 ‰ or more in that window.
  public var sleepHours: Double? { sleep?.hours }
}

/// The fit's load result (DoseResult.load).
public struct LoadFit: Sendable, Equatable {
  /// Per ‰ × h at the app's rate, adjusted for standard drinks and the rest.
  public let fit: DoseFit
  /// 3a: at 0.10, 0.15 or 0.20 ‰ an hour the estimate's direction differs,
  /// or its 95 % range includes 0 at one rate and not another.
  public let clearanceUncertain: Bool
}

public enum AlcoholSleep {
  /// 5c: the window is the first 6 hours of sleep (de Zambotti 2021's measured hours).
  public static let windowHours = 6.0  // science: decisions.md 2026-11-21
  /// 4b: the hours count from 0.05 ‰.
  public static let hoursFromPermille = 0.05  // science: decisions.md 2026-11-21
  /// The clearance check's rates, ‰ an hour (Jones 2010: fasted to fed); the app's is the middle one.
  public static let rates = [0.10, Bac.eliminationPerHour, 0.20]  // science: decisions.md 2026-11-21
  static let appRate = 1

  /// Sleep onset to the earlier of waking and onset + 6 h. Waking: the sleep's
  /// bedtime end, else onset + time asleep; nil without one.
  public static func window(onset: Double?, sleep: Night?) -> (from: Double, to: Double)? {
    guard let onset, let sleep else { return nil }
    guard let wake = sleep.bedtimeEnd.flatMap(parseMs) ?? sleep.asleepS.map({ onset + $0 * 1000 }), wake > onset else {
      return nil
    }
    return (onset, min(wake, onset + windowHours * Stats.hourMs))
  }

  /// The night's alcohol during sleep, or nil when the body or the window is unknown.
  public static func inputs(_ drinks: [Bac.Drink], window: (from: Double, to: Double)?, body: Bac.Body?) -> SleepAlcohol? {
    guard let window, let body else { return nil }
    let all = rates.compactMap { Bac.duringSleep(drinks, from: window.from, to: window.to, body: body, eliminationPerHour: $0) }
    guard all.count == rates.count else { return nil }
    return SleepAlcohol(load: all[appRate].load, hours: all[appRate].hours, loads: all.map(\.load))
  }

  /// DoseNight.alcoholLoads: zeros without alcohol, nil when unknown.
  static func loads(_ alcohol: AlcoholInputs?) -> [Double]? {
    guard let alcohol else { return rates.map { _ in 0 } }
    return alcohol.sleep?.loads
  }

  static func loadTerm(_ i: Int) -> Dose.Term { Dose.Term(key: "load") { $0.alcoholLoads![i] } }

  /// Standard drinks and the load in one fit (with nicotine, caffeine left
  /// and bedtime), only when every analysed night has a load and it varies;
  /// the load also at the other two rates for the clearance check.
  static func fits(_ nights: [DoseNight], _ outcome: DoseOutcome) -> (drinks: DoseFit, load: LoadFit)? {
    guard nights.allSatisfy({ $0.alcoholLoads != nil }) else { return nil }
    func terms(_ i: Int) -> [Dose.Term] { [Dose.terms[0], loadTerm(i)] + Dose.terms.dropFirst() }
    func loadFit(_ i: Int) -> DoseFit? {
      Dose.fitEffect(nights, outcome, terms(i), target: "load", chartX: { $0.alcoholLoads![i] }, toModel: { $0 })
    }
    guard
      let drinks = Dose.fitEffect(
        nights, outcome, terms(appRate), target: "alcohol", chartX: { Dose.doseOf($0, .alcohol) }, toModel: { $0 }),
      drinks.adjustedFor.contains("load"), let load = loadFit(appRate)
    else { return nil }
    // A rate at which no night has alcohol left can't say anything: uncertain.
    let others = rates.indices.filter { $0 != appRate }.map { i in
      Set(nights.map { $0.alcoholLoads![i] }).count > 1 ? loadFit(i) : nil
    }
    return (drinks, LoadFit(fit: load, clearanceUncertain: clearanceUncertain([load] + others)))
  }

  /// 3a: uncertain when a rate has no fit, the estimates' directions differ,
  /// or the 95 % range includes 0 at one rate and not another.
  static func clearanceUncertain(_ fits: [DoseFit?]) -> Bool {
    let all = fits.compactMap { $0 }
    guard all.count == fits.count else { return true }
    let positive = Set(all.map { $0.effect.estimate > 0 })
    let includesZero = Set(all.map { $0.effect.low <= 0 && $0.effect.high >= 0 })
    return positive.count > 1 || includesZero.count > 1
  }

  /// Confounding.sleepLeft: nights with alcohol (10 g or more) with none left
  /// by sleep and with some; nil without such nights or while any lacks a load.
  static func sleepLeft(_ nights: [DoseNight]) -> Confounding.SleepLeft? {
    let drinking = nights.filter { $0.alcoholG >= Dose.exposedAlcoholG }
    guard !drinking.isEmpty, drinking.allSatisfy({ $0.alcoholLoads != nil }) else { return nil }
    let some = drinking.filter { $0.alcoholLoads![appRate] > 0 }.count
    return Confounding.SleepLeft(none: drinking.count - some, some: some)
  }
}

extension Confounding {
  /// With alcohol: none left by sleep vs some left.
  public struct SleepLeft: Sendable, Equatable {
    public let none: Int
    public let some: Int
    /// Under 5 of either.
    public var tooFew: Bool { none < Dose.separateNights || some < Dose.separateNights }
  }
}
