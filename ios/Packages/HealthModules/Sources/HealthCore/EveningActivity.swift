// The evening activity estimate for Suggest a meal (step 4b), from the half
// hours in ActivityMinutes.swift: usual evenings, bedtime and last meal,
// the backtest and the learned correction. Times are food-day minutes
// (04:00 = 240, 01:00 the next night = 1500). Checked in GoalFixtureTests.
import Foundation

// MARK: - Suggest a meal's evening activity estimate

public struct Evening: Sendable, Equatable {
  public var day: String
  public var kcal: [Double]
  public var bed: Double
  public var activity: Double
  public var flags: [String]
}

public struct LiveEstimate: Sendable, Equatable {
  public var day: String
  public var at: String
  public var through: String?
  public var activeSoFar: Double?
  public var raw: Double
  public var correction: Double
  public init(day: String, at: String, through: String?, activeSoFar: Double?, raw: Double, correction: Double) {
    self.day = day
    self.at = at
    self.through = through
    self.activeSoFar = activeSoFar
    self.raw = raw
    self.correction = correction
  }
}

public struct EveningCheck: Sendable, Equatable {
  public var day: String
  public var kind: String
  public var from, bedtime, predicted, raw, actual, miss: Double
  public var flags: [String]
}

public struct EveningAccuracy: Sendable, Equatable {
  public var backtested: Int
  public var live: Int
  public var typicalMiss: Double?
  public var bias: Double?
}

public enum EveningEstimate: Sendable, Equatable {
  case ok(through: String?, from: Double, bed: Double, raw: Double, correction: Double, expected: Double, evenings: Int)
  case unavailable(String)
}

public struct EveningModel: Sendable, Equatable {
  public var split: Split
  public var lastMeal: (min: Double, days: Int)
  public var estimate: EveningEstimate
  public var checks: [EveningCheck]
  public var accuracy: EveningAccuracy
  public static func == (a: EveningModel, b: EveningModel) -> Bool {
    a.split == b.split && a.lastMeal.min == b.lastMeal.min && a.lastMeal.days == b.lastMeal.days && a.estimate == b.estimate
      && a.checks == b.checks && a.accuracy == b.accuracy
  }
}

public enum EveningActivity {
  public static let windowDays = 60  // science: decisions.md 2026-11-22
  public static let minEvenings = 14  // science: decisions.md 2026-11-22
  public static let bedtimeNights = 14  // science: decisions.md 2026-11-22
  public static let minBedtimeNights = 7  // science: decisions.md 2026-11-22
  public static let shrink = 10.0  // science: decisions.md 2026-11-22
  public static let correctionEvenings = 60  // science: decisions.md 2026-11-22
  public static let backtestDays = 60  // science: decisions.md 2026-11-22
  public static let minMealDays = 5  // science: decisions.md 2026-11-22
  public static let defaultLastMeal = 19.0 * 60  // science: decisions.md 2026-11-22

  public static func usualLastMeal(_ lastMeals: [String: Double], today: String) -> (min: Double, days: Int) {
    let from = FoodDay.addDays(today, -windowDays)
    let v = lastMeals.filter { $0.key >= from && $0.key < today }.sorted { $0.key < $1.key }.map(\.value)
    return (v.count >= minMealDays ? Stats.median(v)! : defaultLastMeal, v.count)
  }

  public static func buildEvenings(
    today: String, kcalByDay: [String: [Double]], bedtimes: [String: String], lastMealMin: Double, marked: Set<String>,
    timeZone: TimeZone = FoodDay.timeZone
  ) -> [Evening] {
    var out: [Evening] = []
    for (day, kcal) in kcalByDay.sorted(by: { $0.key < $1.key }) {
      if day >= today { continue }
      guard let iso = bedtimes[FoodDay.addDays(day, 1)] else { continue }
      let bed = ActivityMinutes.minutesAfterNoon(iso, timeZone: timeZone)
      out.append(
        Evening(
          day: day, kcal: kcal, bed: bed,
          activity: ActivityMinutes.windowKcal(kcal, from: lastMealMin, to: ActivityMinutes.afterNoonToDayMin(bed)), flags: []))
    }
    let snapshot = out
    for i in out.indices {
      let e = out[i]
      let from = FoodDay.addDays(e.day, -windowDays + 1)
      let win = snapshot.filter { $0.day >= from && $0.day <= e.day }
      if win.count < minEvenings { continue }
      if e.activity > ActivityMinutes.upperFence(win.map(\.activity))! { out[i].flags.append("high activity") }
      if e.bed > ActivityMinutes.upperFence(win.map(\.bed))! { out[i].flags.append("late bedtime") }
    }
    for i in out.indices where marked.contains(out[i].day) { out[i].flags.append("alcohol, nicotine or other substance that affects sleep") }
    return out
  }

  public static func usualBedtime(_ evenings: [Evening], day: String) -> Double? {
    let nights = Array(evenings.filter { $0.day < day && $0.flags.isEmpty }.suffix(bedtimeNights))
    return nights.count >= minBedtimeNights ? Stats.median(nights.map(\.bed)) : nil
  }

  public static func rawEstimate(_ evenings: [Evening], day: String, from: Double) -> (raw: Double, bed: Double, evenings: Int)? {
    let start = FoodDay.addDays(day, -windowDays)
    let usual = evenings.filter { $0.day >= start && $0.day < day && $0.flags.isEmpty }
    guard usual.count >= minEvenings, let bed = usualBedtime(evenings, day: day) else { return nil }
    let to = ActivityMinutes.afterNoonToDayMin(bed)
    let raw = from >= to ? 0 : Stats.mean(usual.map { ActivityMinutes.windowKcal($0.kcal, from: from, to: to) })!
    return (raw, bed, usual.count)
  }

  public static func biasCorrection(_ rawMisses: [Double]) -> Double {
    let v = Array(rawMisses.suffix(correctionEvenings))
    return Stats.sum(v) / (Double(v.count) + shrink)
  }

  /// The evenings the model works from (its split, the usual last meal).
  static func evenings(
    today: String, activity: [ActivityDay], nights: [(day: String, bedtimeStart: String?)], lastMeals: [String: Double],
    markedEvenings: Set<String>, timeZone: TimeZone
  ) -> (split: Split, lastMeal: (min: Double, days: Int), evenings: [Evening]) {
    let split = ActivityMinutes.chooseSplit(activity, today: today)
    var kcalByDay: [String: [Double]] = [:]
    for d in activity where d.day < today {
      if let k = ActivityMinutes.halfHourKcal(d, split.rule) { kcalByDay[d.day] = k }
    }
    var bedtimes: [String: String] = [:]
    for n in nights { if let b = n.bedtimeStart { bedtimes[n.day] = b } }
    let lastMeal = usualLastMeal(lastMeals, today: today)
    let evenings = buildEvenings(
      today: today, kcalByDay: kcalByDay, bedtimes: bedtimes, lastMealMin: lastMeal.min, marked: markedEvenings,
      timeZone: timeZone)
    return (split, lastMeal, evenings)
  }

  public static func model(
    today: String, activity: [ActivityDay], nights: [(day: String, bedtimeStart: String?)], lastMeals: [String: Double],
    live: [LiveEstimate], todaySource: Device?, markedEvenings: Set<String>, timeZone: TimeZone = FoodDay.timeZone
  ) -> EveningModel {
    let (split, lastMeal, evenings) = evenings(
      today: today, activity: activity, nights: nights, lastMeals: lastMeals, markedEvenings: markedEvenings,
      timeZone: timeZone)
    var byDay: [String: Evening] = [:]
    for e in evenings { byDay[e.day] = e }
    var totals: [String: Double?] = [:]
    for d in activity { totals[d.day] = d.activeKcal }
    var liveByDay: [String: LiveEstimate] = [:]
    for l in live {
      if let prev = liveByDay[l.day], !(l.at > prev.at) { continue }
      liveByDay[l.day] = l
    }

    var checks: [EveningCheck] = []
    var rawMisses: [Double] = []
    for i in stride(from: backtestDays, through: 1, by: -1) {
      let day = FoodDay.addDays(today, -i)
      guard let e = byDay[day] else { continue }
      let bedtime = ActivityMinutes.afterNoonToDayMin(e.bed)
      var check: EveningCheck?
      if let l = liveByDay[day] {
        let from = l.through.map { ActivityMinutes.minutesIntoDay($0, day: day, timeZone: timeZone) } ?? ActivityMinutes.dayStart
        let final = totals[day] ?? nil
        let actual: Double
        if let final, let so = l.activeSoFar { actual = max(0, final - so) } else {
          actual = ActivityMinutes.windowKcal(e.kcal, from: from, to: bedtime)
        }
        let predicted = max(0, l.raw + l.correction)
        check = EveningCheck(
          day: day, kind: "live", from: from, bedtime: bedtime, predicted: predicted, raw: l.raw, actual: actual,
          miss: actual - predicted, flags: e.flags)
      } else {
        let from = lastMeals[day] ?? lastMeal.min
        if let r = rawEstimate(evenings, day: day, from: from) {
          let predicted = max(0, r.raw + biasCorrection(rawMisses))
          let actual = ActivityMinutes.windowKcal(e.kcal, from: from, to: bedtime)
          check = EveningCheck(
            day: day, kind: "backtest", from: from, bedtime: bedtime, predicted: predicted, raw: r.raw, actual: actual,
            miss: actual - predicted, flags: e.flags)
        } else if !e.flags.isEmpty {
          check = EveningCheck(
            day: day, kind: "backtest", from: from, bedtime: bedtime, predicted: 0, raw: 0, actual: e.activity, miss: 0,
            flags: e.flags)
        }
      }
      guard let c = check else { continue }
      checks.append(c)
      if c.flags.isEmpty { rawMisses.append(c.actual - c.raw) }
    }
    let counted = checks.filter { $0.flags.isEmpty }
    let accuracy = EveningAccuracy(
      backtested: counted.filter { $0.kind == "backtest" }.count, live: counted.filter { $0.kind == "live" }.count,
      typicalMiss: Stats.mean(counted.map { abs($0.miss) }), bias: Stats.mean(counted.map(\.miss)))

    let estimate: EveningEstimate
    if todaySource == nil {
      estimate = .unavailable("Connect Oura in Settings for an evening estimate.")
    } else {
      let through = activity.first { $0.day == today }?.through ?? nil
      let from = through.map { ActivityMinutes.minutesIntoDay($0, day: today, timeZone: timeZone) } ?? ActivityMinutes.dayStart
      if let r = rawEstimate(evenings, day: today, from: from) {
        let correction = biasCorrection(rawMisses)
        estimate = .ok(
          through: through, from: from, bed: r.bed, raw: r.raw, correction: correction,
          expected: max(0, jsRound(r.raw + correction)), evenings: r.evenings)
      } else {
        let lo = FoodDay.addDays(today, -windowDays)
        let usual = evenings.filter { $0.flags.isEmpty && $0.day >= lo }.count
        estimate = .unavailable("Needs \(minEvenings) evenings of Oura data with sleep (\(usual) so far).")
      }
    }
    return EveningModel(split: split, lastMeal: lastMeal, estimate: estimate, checks: checks.reversed(), accuracy: accuracy)
  }
}
