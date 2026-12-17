// What followed a night against your own normal (outcomes: sleep vs the
// last 60 unmarked nights, HRV recovery, the next day vs your usual days,
// the next gym session vs its trend), and the page that puts a night's
// inputs (NightSummary.swift) and outcomes together (nightSummary). Checked
// by NightFixtureTests.
import Foundation

// MARK: - Outcomes

/// A number against your normal.
public struct VsNormal: Sendable, Equatable {
  public let value: Double
  public let normal: Double
  /// value − normal; HRV: % vs normal.
  public let diff: Double
  /// HRV only: in SDs of ln HRV.
  public let sds: Double?
  public let n: Int
}

public enum Recovery: Sendable, Equatable {
  case within
  case back(Int)
  case interrupted(Int)
  case notYet(Int)
  case notBack(Int)
}

public struct SleepOutcomes: Sendable, Equatable {
  public let source: Device
  public let baselineNights: Int
  public let hrv: VsNormal?
  public let lowestHr: VsNormal?
  public let avgHr: VsNormal?
  public let latencyMin: VsNormal?
  public let efficiency: VsNormal?
  public let deepMin: VsNormal?
  public let deepPct: VsNormal?
  public let remMin: VsNormal?
  public let remPct: VsNormal?
  public let readiness: VsNormal?
  public let recovery: Recovery?
}

/// A logged food entry as far as the next day's calories go.
public struct DayFood: Sendable, Equatable {
  public struct Item: Sendable, Equatable {
    public let abv: Double?
    public let substance: String?
    public let kcal100: Double
    public let grams: Double
    public init(abv: Double?, substance: String?, kcal100: Double, grams: Double) {
      self.abv = abv
      self.substance = substance
      self.kcal100 = kcal100
      self.grams = grams
    }
  }
  public let day: String
  public let items: [Item]
  public init(day: String, items: [Item]) {
    self.day = day
    self.items = items
  }
}

public struct SessionVsTrend: Sendable, Equatable {
  public let at: String
  public let exercises: Int
  public let medianPct: Double
}

public enum NightOutcomes {
  public static let baselineNights = 60  // science: decisions.md 2026-11-22
  public static let baselineDays = 120  // science: decisions.md 2026-12-06
  public static let minBaseline = 7  // science: decisions.md 2026-12-06
  /// The HRV recovery's normal range, as `Readiness.swcSd` (Le Meur 2013 via Buchheit 2014).
  public static let swcSd = 0.5  // science: decisions.md 2026-11-21
  public static let recoveryNights = 7  // science: decisions.md 2026-12-06
  public static let usualDays = 28  // science: decisions.md 2026-12-06
  public static let minUsualDays = 7  // science: decisions.md 2026-12-06
  public static let gymWithinHours = 72.0  // science: decisions.md 2026-12-06
  public static let trendDays = 42.0  // science: decisions.md 2026-12-06
  public static let minTrendSessions = 3  // science: decisions.md 2026-12-06
  public static let minExercises = 2  // science: decisions.md 2026-12-06

  /// Unmarked, or marked only by the user's pattern (`LateDoses.withPatterns`);
  /// never a night after a day marked not logged for substances (`UnknownNights`).
  public static func inNormal(_ n: Night) -> Bool { !n.unknown && (n.mark?.pattern ?? true) }

  /// The last 60 nights in the normal (`inNormal`) before `sleep` (within 120 days), same device.
  public static func baselineNights(_ sleep: Night, _ nights: [Night]) -> [Night] {
    SleepHistory(nights).baseline(sleep)
  }

  /// Every night grouped by device and sorted by day once, so each sleep's
  /// normal is a binary search and a walk back over at most its 120 days,
  /// not a filter and sort of every night per sleep (Insights' year of
  /// nights, 2026-11-12).
  public struct SleepHistory: Sendable {
    let nights: [Night]
    /// Per device: positions in `nights`, by day, then input order.
    let sorted: [Device: [Int]]
    /// Per device: the night of each day (the last one given wins).
    let byDay: [Device: [String: Night]]

    public init(_ nights: [Night]) {
      self.nights = nights
      var sorted: [Device: [Int]] = [:]
      var byDay: [Device: [String: Night]] = [:]
      for (i, n) in nights.enumerated() {
        sorted[n.source, default: []].append(i)
        byDay[n.source, default: [:]][n.day] = n
      }
      self.sorted = sorted.mapValues { $0.sorted { nights[$0].day != nights[$1].day ? nights[$0].day < nights[$1].day : $0 < $1 } }
      self.byDay = byDay
    }

    /// baselineNights: newest day first, a day's nights in input order.
    public func baseline(_ sleep: Night) -> [Night] {
      guard let list = sorted[sleep.source] else { return [] }
      let from = FoodDay.addDays(sleep.day, -baselineDays)
      // The first position on or after the sleep's day.
      var lo = 0
      var hi = list.count
      while lo < hi {
        let mid = (lo + hi) / 2
        if nights[list[mid]].day < sleep.day { lo = mid + 1 } else { hi = mid }
      }
      var out: [Night] = []
      var end = lo
      while end > 0 && out.count < NightOutcomes.baselineNights {
        let day = nights[list[end - 1]].day
        if day < from { break }
        var start = end - 1
        while start > 0 && nights[list[start - 1]].day == day { start -= 1 }
        for k in start..<end where inNormal(nights[list[k]]) && out.count < NightOutcomes.baselineNights {
          out.append(nights[list[k]])
        }
        end = start
      }
      return out
    }
  }

  static func vs(_ value: Double?, _ base: [Double?]) -> VsNormal? {
    let v = base.compactMap { $0 }.filter(\.isFinite)
    guard let value, v.count >= minBaseline else { return nil }
    let normal = Stats.mean(v)!
    return VsNormal(value: value, normal: normal, diff: value - normal, sds: nil, n: v.count)
  }

  static func pctOf(_ part: Double?, _ whole: Double?) -> Double? {
    guard let part, let whole, whole != 0 else { return nil }
    return part / whole * 100
  }

  static func hrvVs(_ value: Double?, _ base: [Night]) -> (vs: VsNormal, lnMean: Double, lnSd: Double)? {
    let ln = base.compactMap { $0.hrv }.filter { $0 > 0 }.map { Foundation.log($0) }
    guard let value, value > 0, ln.count >= minBaseline else { return nil }
    let m = Stats.mean(ln)!
    let s = Stats.sd(ln)
    let x = Foundation.log(value)
    return (
      VsNormal(value: value, normal: exp(m), diff: (exp(x - m) - 1) * 100, sds: s > 0 ? (x - m) / s : 0, n: ln.count), m, s
    )
  }

  /// Nights until HRV is back within your normal range (≥ mean − 0.5 SD).
  public static func hrvRecovery(_ sleep: Night, _ nights: [Night], lnMean: Double, lnSd: Double, today: String) -> Recovery? {
    hrvRecovery(sleep, SleepHistory(nights), lnMean: lnMean, lnSd: lnSd, today: today)
  }

  static func hrvRecovery(_ sleep: Night, _ history: SleepHistory, lnMean: Double, lnSd: Double, today: String) -> Recovery? {
    guard let h = sleep.hrv, h > 0 else { return nil }
    let low = lnMean - swcSd * lnSd
    if Foundation.log(h) >= low { return .within }
    let byDay = history.byDay[sleep.source] ?? [:]
    for k in 1...recoveryNights {
      let day = FoodDay.addDays(sleep.day, k)
      if day > today { return .notYet(k - 1) }
      let n = byDay[day]
      if let n, !inNormal(n) { return .interrupted(k - 1) }
      if let v = n?.hrv, v > 0, Foundation.log(v) >= low { return .back(k) }
    }
    return .notBack(recoveryNights)
  }

  /// Sleep outcomes vs your normal.
  public static func sleepOutcomes(_ sleep: Night, _ nights: [Night], today: String) -> SleepOutcomes {
    sleepOutcomes(sleep, SleepHistory(nights), today: today)
  }

  /// Many sleeps against the same nights: build the history once.
  public static func sleepOutcomes(_ sleep: Night, _ history: SleepHistory, today: String) -> SleepOutcomes {
    let base = history.baseline(sleep)
    let hrv = hrvVs(sleep.hrv, base)
    func share(_ n: Night, _ part: Double?) -> Double? { pctOf(part, n.asleepS) }
    func minutes(_ s: Double?) -> Double? { s.map { $0 / 60 } }
    return SleepOutcomes(
      source: sleep.source, baselineNights: base.count, hrv: hrv?.vs,
      lowestHr: vs(sleep.lowestHr, base.map(\.lowestHr)), avgHr: vs(sleep.avgHr, base.map(\.avgHr)),
      latencyMin: vs(sleep.latencyMin, base.map(\.latencyMin)), efficiency: vs(sleep.efficiency, base.map(\.efficiency)),
      deepMin: vs(minutes(sleep.deepS), base.map { minutes($0.deepS) }),
      deepPct: vs(share(sleep, sleep.deepS), base.map { share($0, $0.deepS) }),
      remMin: vs(minutes(sleep.remS), base.map { minutes($0.remS) }),
      remPct: vs(share(sleep, sleep.remS), base.map { share($0, $0.remS) }),
      readiness: vs(sleep.readiness, base.map(\.readiness)),
      recovery: hrv.flatMap { hrvRecovery(sleep, history, lnMean: $0.lnMean, lnSd: $0.lnSd, today: today) })
  }

  /// kcal per logged food day, drinks left out.
  public static func foodKcalByDay(_ entries: [DayFood]) -> [String: Double] {
    let logged = Set(
      entries.filter { !Nutrition.isNonMealEntry($0.items.map { MealTagItem(abv: $0.abv, substance: $0.substance) }) }.map(\.day))
    var out: [String: Double] = [:]
    for e in entries where logged.contains(e.day) {
      out[e.day, default: 0] += e.items.filter { $0.abv == nil }.reduce(0) { $0 + ($1.kcal100 * $1.grams) / 100 }
    }
    return out
  }

  /// A day against the median of the 28 days before it, unmarked days with data only.
  public static func vsUsualDays(_ day: String, _ values: [String: Double], _ marked: Set<String>) -> VsNormal? {
    guard let value = values[day] else { return nil }
    var base: [Double] = []
    for k in 1...usualDays {
      let d = FoodDay.addDays(day, -k)
      if let v = values[d], !marked.contains(d) { base.append(v) }
    }
    guard base.count >= minUsualDays else { return nil }
    let normal = Stats.median(base)!
    return VsNormal(value: value, normal: normal, diff: value - normal, sds: nil, n: base.count)
  }

  static func e1rm(_ sets: [DeloadSet]) -> Double? {
    Strength.sessionE1rm(sets.map { MetricSet(reps: $0.reps, weightKg: $0.weightKg, isWarmup: $0.isWarmup, rir: $0.rir) })
  }

  /// The first gym session within 72 h after sleep onset vs each exercise's 6-week trend.
  public static func nextSessionVsTrend(_ sets: [DeloadSet], onset: Double) -> SessionVsTrend? {
    var dates: [String] = []
    var seen = Set<String>()
    for s in sets where seen.insert(s.date).inserted { dates.append(s.date) }
    let next = dates.enumerated().compactMap { i, d -> (i: Int, d: String, t: Double)? in
      guard let t = parseMs(d), t >= onset, t <= onset + gymWithinHours * Stats.hourMs else { return nil }
      return (i, d, t)
    }.sorted { $0.t != $1.t ? $0.t < $1.t : $0.i < $1.i }.first
    guard let next else { return nil }
    func x(_ t: Double) -> Double { t / Stats.dayMs }
    var exercises: [String] = []
    var seenEx = Set<String>()
    for s in sets where s.date == next.d && seenEx.insert(s.exerciseId).inserted { exercises.append(s.exerciseId) }
    var pcts: [Double] = []
    for ex in exercises {
      guard let e = e1rm(sets.filter { $0.date == next.d && $0.exerciseId == ex }) else { continue }
      var order: [String] = []
      var before: [String: [DeloadSet]] = [:]
      for s in sets {
        guard s.exerciseId == ex, let t = parseMs(s.date), t < next.t, t >= next.t - trendDays * Stats.dayMs else { continue }
        if before[s.date] == nil { order.append(s.date) }
        before[s.date, default: []].append(s)
      }
      let pts: [(x: Double, y: Double)] = order.compactMap { d in
        guard let y = e1rm(before[d]!), let t = parseMs(d) else { return nil }
        return (x(t), y)
      }
      if pts.count < minTrendSessions { continue }
      guard let k = Deload.slope(pts) else { continue }
      let mx = Stats.mean(pts.map(\.x))!
      let my = Stats.mean(pts.map(\.y))!
      let expected = my + k * (x(next.t) - mx)
      if expected > 0 { pcts.append((e / expected - 1) * 100) }
    }
    guard pcts.count >= minExercises else { return nil }
    return SessionVsTrend(at: next.d, exercises: pcts.count, medianPct: Stats.median(pcts)!)
  }
}

// MARK: - The page (nightSummary)

public struct NextDay: Sendable, Equatable {
  public let day: String
  /// False while that day is still going.
  public let complete: Bool
  public let steps: VsNormal?
  public let food: VsNormal?
}

public struct NightSummary: Sendable, Equatable {
  public let day: String
  public let unit: SleepUnit
  public let mark: NightMark?
  public let inputs: NightInputs
  public let outcomes: SleepOutcomes?
  public let nextDay: NextDay?
  public let session: SessionVsTrend?
  /// The evening was marked not logged for substances: no mark, no reasons.
  public var substancesNotLogged = false
}

extension NightSummaries {
  /// The summary for one evening's food day, or nil when nothing is known about it.
  public static func summary(
    day: String, nights: [Night], nightsOut: [NightInfo], steps: [String: Double], foods: [FoodLog], dayFoods: [DayFood],
    intake: [IntakeLog], sets: [DeloadSet]?, body: Bac.Body?, today: String, foodToday: String,
    servings: [String: Double] = [:], timeZone: TimeZone = FoodDay.timeZone,
    halfLifeH: Double = CaffeineClearance.halfLifeHours, substancesNotLogged: Set<String> = []
  ) -> NightSummary? {
    let units = sleepUnits(nights, nightsOut)
    guard let unit = unitForDay(units, day) else { return nil }
    let own = unitLogs(unit, nightsOut, foods: foods, intake: intake)
    let inputs = nightInputs(
      unit: unit, foods: own.foods, intake: own.intake, allFoods: foods, allIntake: intake, body: body, servings: servings,
      timeZone: timeZone, halfLifeH: halfLifeH)
    let nextDayKey = unit.sleep?.day ?? FoodDay.addDays(unit.day, 1)
    let unusual = unusualDays(units)
    let complete = nextDayKey < foodToday
    return NightSummary(
      day: day, unit: unit, mark: unit.sleep?.mark, inputs: inputs,
      outcomes: unit.sleep.flatMap { unit.noSleep ? nil : NightOutcomes.sleepOutcomes($0, nights, today: today) },
      nextDay: NextDay(
        day: nextDayKey, complete: complete,
        steps: complete ? NightOutcomes.vsUsualDays(nextDayKey, steps, unusual) : nil,
        food: complete ? NightOutcomes.vsUsualDays(nextDayKey, NightOutcomes.foodKcalByDay(dayFoods), unusual) : nil),
      session: sets.flatMap { s in unit.onset.flatMap { NightOutcomes.nextSessionVsTrend(s, onset: $0) } },
      substancesNotLogged: substancesNotLogged.contains(unit.day) || unit.sleep?.unknown == true)
  }
}
