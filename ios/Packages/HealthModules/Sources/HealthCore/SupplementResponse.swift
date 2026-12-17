// Supplements and sleep, the caffeine
// half-life fitted from your nights and the nights
// behind Insights → Substances and sleep.
import Foundation

/// A supplement in the picker: its key, its latest name and its first log's food day.
public struct SupplementInfo: Sendable, Equatable, Identifiable {
  public let key: String
  public let name: String
  public let since: String
  public var id: String { key }
  public init(key: String, name: String, since: String) {
    self.key = key
    self.name = name
    self.since = since
  }
}

public struct SupplementResult: Sendable, Equatable {
  public enum Kind: Sendable, Equatable {
    case none
    /// Points: x unused (0), y the difference vs matched nights without it.
    case matched(DoseMatched)
    /// Points: x 0 (without) or 1 (with); line from 0 to 1.
    case regression(DoseFit)
  }
  public let key: String
  public let outcome: DoseOutcome
  public let source: Device?
  public let nights: Int
  public let exposed: Int
  public let clean: Int
  /// Known nights left out: nights out, alcohol, nicotine or a supplement that affects sleep.
  public let leftOut: Int
  /// Median minutes from the last dose to sleep onset on the nights with it.
  public let timingMin: Double?
  public let kind: Kind
}

public struct SupplementConfounding: Sendable, Equatable {
  public struct Together: Sendable, Equatable {
    public let key: String
    public let nights: Int
    public let without: Int
    public let tooFew: Bool
  }
  /// The caffeine level's line (mg left at sleep onset) the late counts use.
  public let lateCaffeineMg: Double
  public let lateCaffeineWith: Int
  public let withN: Int
  public let lateCaffeineWithout: Int
  public let withoutN: Int
  public let bedtimeWith: Double?
  public let bedtimeWithout: Double?
  public let together: [Together]
}

public enum HalfLifeFit: Sendable, Equatable {
  case fitted(halfLifeH: Double, lowH: Double, highH: Double, nights: Int)
  case notYet(nights: Int, neededNights: Int, timingSdH: Double?, timing: Bool)
}

/// A supplement's two switches by supplementKey (2026-11-21): Affects
/// sleep (its late hours, half-life and effect, 2026-11-25) and Show in
/// Insights.
public struct SupplementSwitches: Sendable, Equatable {
  public let sleepHours: [String: Double]
  public let hidden: Set<String>
  /// Half-lives in hours, of names with Affects sleep on.
  public let halfLives: [String: Double]
  /// Names with Affects sleep on whose effect is positive (a sleep aid).
  public let positive: Set<String>

  public init(
    sleepHours: [String: Double] = [:], hidden: Set<String> = [], halfLives: [String: Double] = [:], positive: Set<String> = []
  ) {
    self.sleepHours = sleepHours
    self.hidden = hidden
    self.halfLives = halfLives
    self.positive = positive
  }

  /// Library items and supplement foods: items sharing a name share its
  /// logs, so the longest hours and the longest half-life count, the name
  /// is positive only when no item of it is negative (so a stimulant is
  /// never taken for an aid), and it is hidden only when every item of it
  /// is switched off.
  public static func of(
    _ items: [(name: String, sleepHours: Double?, halfLife: Double?, positive: Bool, inInsights: Bool)]
  ) -> SupplementSwitches {
    var hours: [String: Double] = [:]
    var halfLives: [String: Double] = [:]
    var positive = Set<String>()
    var negative = Set<String>()
    var shown = Set<String>()
    var off = Set<String>()
    for i in items {
      let k = NightSummaries.supplementKey(i.name)
      if let h = i.sleepHours {
        hours[k] = max(hours[k] ?? 0, h)
        if let t = i.halfLife { halfLives[k] = max(halfLives[k] ?? 0, t) }
        if i.positive { positive.insert(k) } else { negative.insert(k) }
      }
      if i.inInsights { shown.insert(k) } else { off.insert(k) }
    }
    return SupplementSwitches(
      sleepHours: hours, hidden: off.subtracting(shown), halfLives: halfLives, positive: positive.subtracting(negative))
  }
}

public enum SupplementResponse {
  static let fi = Locale(identifier: "fi_FI")

  /// Each supplement logged in the window with its first log's food day; names logged before it are known from `fromDay`.
  public static func starts(
    _ logs: [(name: String, at: String)], before: [String], fromDay: String, timeZone: TimeZone = FoodDay.timeZone
  ) -> [SupplementInfo] {
    let earlier = Set(before.map(NightSummaries.supplementKey))
    var order: [String] = []
    var by: [String: (name: String, first: Double, last: Double)] = [:]
    for l in logs {
      let key = NightSummaries.supplementKey(l.name)
      guard !key.isEmpty, let t = parseMs(l.at) else { continue }
      if var prev = by[key] {
        if t >= prev.last { prev = (l.name, prev.first, t) }
        prev.first = min(prev.first, t)
        by[key] = prev
      } else {
        order.append(key)
        by[key] = (l.name, t, t)
      }
    }
    return order.map { key in
      let v = by[key]!
      let first = FoodDay.foodDayKey(dateFromMs(v.first), timeZone: timeZone)
      return SupplementInfo(key: key, name: v.name, since: earlier.contains(key) && fromDay < first ? fromDay : first)
    }.sorted { $0.name.compare($1.name, locale: fi) == .orderedAscending }
  }

  /// A night out, or alcohol (≥ 10 g), nicotine or a supplement that
  /// affects sleep without one; `key`'s own dose doesn't leave its night out.
  public static func isLeftOut(_ n: DoseNight, except key: String? = nil) -> Bool {
    n.nightOut || Dose.isExposed(n, .alcohol) || Dose.isExposed(n, .nicotine)
      || n.affectsSleep.contains { $0 != key }
  }

  /// Known nights not left out, and how many known ones were left out
  /// (`key`: the supplement compared, whose own nights stay).
  public static func nights(_ all: [DoseNight], since: String, key: String? = nil) -> (nights: [DoseNight], leftOut: Int) {
    let known = all.filter { $0.day >= since }
    let out = known.filter { isLeftOut($0, except: key) }
    return (known.filter { !isLeftOut($0, except: key) }, out.count)
  }

  public static func response(
    _ all: [DoseNight], _ s: SupplementInfo, _ outcome: DoseOutcome, _ opts: DoseOptions = .web
  ) -> SupplementResult {
    let kept = nights(all, since: s.since, key: s.key)
    let (source, list) = Dose.analysedNights(kept.nights, outcome)
    let exposed = list.filter { $0.took(s.key) }
    let clean = list.filter { !$0.took(s.key) }
    let timing = exposed.compactMap { $0.supplements[s.key] ?? nil }
    func result(_ kind: SupplementResult.Kind) -> SupplementResult {
      SupplementResult(
        key: s.key, outcome: outcome, source: source, nights: list.count, exposed: exposed.count, clean: clean.count,
        leftOut: kept.leftOut, timingMin: Stats.median(timing), kind: kind)
    }
    if exposed.isEmpty { return result(.none) }
    if exposed.count >= Dose.fitNights && clean.count >= Dose.fitNights {
      let taken = Dose.Term(key: "taken") { $0.took(s.key) ? 1 : 0 }
      if let fit = Dose.fitEffect(
        list, outcome, [taken, Dose.caffeineLeft, Dose.bedtime], target: "taken", chartX: taken.x, toModel: { $0 })
      {
        return result(
          .regression(
            DoseFit(
              n: fit.n, effect: fit.effect, dataShare: fit.dataShare, adjustedFor: fit.adjustedFor.filter { $0 != "taken" },
              points: fit.points, line: fit.line)))
      }
    }
    let m = Dose.matchNights(exposed, clean, outcome, matchDays: opts.matchDays, bedtimeMin: opts.matchBedtimeMin)
    return result(
      .matched(
        Dose.matchedSummary(
          m, outcome,
          points: m.pairs.map { DosePoint(day: $0.night.day, x: 0, y: Dose.shown(outcome, $0.diff), matches: $0.matches) })))
  }

  /// How a supplement's analysed nights differ besides the supplement itself;
  /// `among`: the supplements Insights shows (nil = all), so one switched
  /// off isn't named as taken together.
  public static func confounding(
    _ nights: [DoseNight], key: String, _ opts: DoseOptions = .web, among: Set<String>? = nil
  ) -> SupplementConfounding {
    let withIt = nights.filter { $0.took(key) }
    let without = nights.filter { !$0.took(key) }
    func late(_ l: [DoseNight]) -> Int { l.filter { Dose.isExposed($0, .caffeine, opts) }.count }
    func bed(_ l: [DoseNight]) -> Double? { Stats.median(l.compactMap(\.bedtimeMin)) }
    var others: [String: Int] = [:]
    for n in withIt { for k in n.supplements.keys where k != key && among?.contains(k) != false { others[k, default: 0] += 1 } }
    return SupplementConfounding(
      lateCaffeineMg: opts.caffeineNightMg, lateCaffeineWith: late(withIt), withN: withIt.count, lateCaffeineWithout: late(without), withoutN: without.count,
      bedtimeWith: bed(withIt), bedtimeWithout: bed(without),
      together: others.map { k, together in
        let alone = withIt.count - together
        return SupplementConfounding.Together(key: k, nights: together, without: alone, tooFew: alone < Dose.separateNights)
      }.sorted { a, b in a.nights != b.nights ? a.nights > b.nights : a.key.compare(b.key, locale: fi) == .orderedAscending })
  }
}

public enum CaffeineHalfLife {
  /// The half-lives tried (h): EFSA's 2–8 h range in half hours.
  public static let gridH = (low: 2.0, high: 8.0, step: 0.5)  // science: decisions.md 2026-11-22
  public static let grid = (0...Int((gridH.high - gridH.low) / gridH.step)).map { gridH.low + Double($0) * gridH.step }
  public static let priorMedianH = CaffeineClearance.halfLifeHours
  /// The prior keeps 95 % within this factor of the median (4 h: 2–8 h).
  public static let priorFactor95 = 2.0  // science: decisions.md 2026-11-22
  static let priorSdLn = log(priorFactor95) / 1.96
  public static let minNights = 40  // science: decisions.md 2026-11-22
  public static let minTimingSdH = 1.5  // science: decisions.md 2026-11-22
  /// The fitted half-life's range: its 10th to 90th centile (an 80 % range; method).
  public static let rangeCentiles = (low: 0.1, high: 0.9)  // science: decisions.md 2026-12-06
  static let outcomes: [DoseOutcome] = [.latency, .deep, .efficiency, .hrv]

  /// Most likely half-life (posterior median) with an 80 % range, or why not yet.
  public static func fit(_ nights: [DoseNight]) -> HalfLifeFit {
    let withCaffeine = nights.filter { !$0.caffeineDoses.isEmpty }
    let lastDose = withCaffeine.map { $0.caffeineDoses.map(\.hoursBefore).min()! }
    let timingSdH = lastDose.count > 1 ? Stats.sd(lastDose) : nil
    let notYet = { (timing: Bool) in
      HalfLifeFit.notYet(nights: withCaffeine.count, neededNights: minNights, timingSdH: timingSdH, timing: timing)
    }
    if withCaffeine.count < minNights { return notYet(false) }
    guard let timingSdH, timingSdH >= minTimingSdH else { return notYet(true) }

    var logLik = grid.map { _ in 0.0 }
    var used = 0
    for outcome in outcomes {
      let rows = Dose.analysedNights(nights, outcome).nights
      if rows.count < minNights { continue }
      let adjust: [(DoseNight) -> Double] = [
        { Alcohol.standardDrinks($0.alcoholG) }, { $0.nicotine }, { $0.bedtimeMin! / 60 },
      ].filter { f in Set(rows.map(f)).count > 1 }
      let ll = grid.map { h -> Double? in
        guard
          let fit = Regression.leastSquares(
            rows.map { n in [1, CaffeineClearance.leftOf(n.caffeineDoses, halfLifeH: h) / 100] + adjust.map { $0(n) } },
            rows.map { $0.outcomes[outcome]! })
        else { return nil }
        return -(Double(rows.count) / 2) * log(max(1e-12, fit.sigma * fit.sigma * Double(fit.df)))
      }
      if ll.contains(where: { $0 == nil }) { continue }
      for (i, v) in ll.enumerated() { logLik[i] += v! }
      used += 1
    }
    if used == 0 { return notYet(false) }

    let logPost = grid.enumerated().map { i, h -> Double in
      let z = (log(h) - log(priorMedianH)) / priorSdLn
      return logLik[i] / Double(used) - 0.5 * z * z
    }
    let top = logPost.max()!
    let w = logPost.map { exp($0 - top) }
    let total = w.reduce(0, +)
    var cdf: [Double] = []
    var acc = 0.0
    for v in w {
      cdf.append((acc + v) / total)
      acc += v
    }
    // A NaN in the posterior leaves no index; the top of the grid, not a trap.
    func at(_ q: Double) -> Double { grid[cdf.firstIndex { $0 >= q } ?? grid.count - 1] }
    return .fitted(halfLifeH: at(0.5), lowH: at(rangeCentiles.low), highH: at(rangeCentiles.high), nights: withCaffeine.count)
  }
}

public enum DoseNights {
  /// Every sleep from `since` (at most a year back) with what you had before
  /// it, its outcomes against its own normal and the next day against your
  /// usual days once that day is over (doseNights). `lastMeals`: each food
  /// day's last timed meal (meals only, ISO), for the night's meal gap.
  /// `sex` and `weights` (the trend, ascending) give each night's body for
  /// the alcohol during sleep; without them its load is unknown. `heightCm`
  /// (Settings) picks Forrest's r over Widmark's (Bac.r).
  public static func build(
    nights: [Night], nightsOut: [NightInfo], steps: [String: Double], kcal: [String: Double], foods: [FoodLog],
    intake: [IntakeLog], since: String, today: String, foodToday: String, lastMeals: [String: String] = [:],
    timeZone: TimeZone = FoodDay.timeZone, halfLifeH: Double = CaffeineClearance.halfLifeHours,
    sex: Sex? = nil, weights: [TrendPoint] = [], heightCm: Double? = nil
  ) -> [DoseNight] {
    let from = max(since, FoodDay.addDays(today, -Dose.maxDays))
    // Parsed and indexed once; each night then takes its range by binary
    // search (a year of nights × a year of logs was a scan per night).
    let foodTimes = TimeIndex(foods.map(\.eatenAt))
    let intakeTimes = TimeIndex(intake.map { Optional($0.takenAt) })
    let units = NightSummaries.sleepUnits(nights, nightsOut)
    let unusual = NightSummaries.unusualDays(units)
    let history = NightOutcomes.SleepHistory(nights)
    let windows = NightSummaries.OutWindows(nightsOut)
    var out: [DoseNight] = []
    for unit in units {
      guard let sleep = unit.sleep, !unit.noSleep, unit.day >= from else { continue }
      let onset = unit.onset ?? unit.to
      let lo = ([unit.from, onset - CaffeineClearance.windowHours * Stats.hourMs]
        + unit.nightsOut.map { parseMs($0.row.startedAt) ?? .nan }).min()!
      let hi = ([unit.to, onset] + unit.nightsOut.map { n in n.end.flatMap { parseMs($0.at) } ?? unit.to }).max()!
      let f = foodTimes.positions(from: lo, to: hi, through: true).map { foods[$0] }
      let i = intakeTimes.positions(from: lo, to: hi, through: true).map { intake[$0] }
      let own = NightSummaries.unitLogs(unit, windows, foods: f, intake: i)
      let inputs = NightSummaries.nightInputs(
        unit: unit, foods: own.foods, intake: own.intake, allFoods: f, allIntake: i,
        body: sex.flatMap { s in Bac.trendWeight(weights, unit.day).map { Bac.Body(sex: s, weightKg: $0, heightCm: heightCm) } },
        timeZone: timeZone,
        halfLifeH: halfLifeH)
      let next = sleep.day
      func diff(_ values: [String: Double]) -> Double? {
        next < foodToday ? NightOutcomes.vsUsualDays(next, values, unusual)?.diff : nil
      }
      if let row = Dose.doseNight(
        unit, inputs, NightOutcomes.sleepOutcomes(sleep, history, today: today), steps: diff(steps), kcal: diff(kcal),
        lastMealAt: lastMeals[unit.day], timeZone: timeZone)
      {
        out.append(row)
      }
    }
    return out
  }
}
