// Today's pure rules (step 6a): the gym and food streaks (weeklyStreak,
// dailyStreak), the gym streak's session times (activityTimes with
// sameWorkout and dedupeWorkouts), last night's HRV vs the 14 nights
// before (hrvAverageBefore), the last meal → bed gap (mealToBedMinutes),
// the missing-night text (missingNightText) and profileComplete. Checked
// in TodayFixtureTests.
import Foundation

/// A Monday–Sunday streak.
public struct WeeklyStreak: Sendable, Equatable {
  /// Consecutive qualifying weeks.
  public let streak: Int
  /// Sessions so far this week.
  public let thisWeek: Int
  public let thisWeekMet: Bool
}

/// A recorded workout or run, for removing cross-source duplicates.
public struct TimedActivity: Sendable, Equatable {
  /// "apple_health", "manual" or "oura".
  public let source: String
  public let startedAt: String
  public let durationS: Double

  public init(source: String, startedAt: String, durationS: Double) {
    self.source = source
    self.startedAt = startedAt
    self.durationS = durationS
  }
}

public enum Today {
  /// Weekly goals (Monday–Sunday) on Today: the gym frequency until it's set
  /// in Settings → Gym; a 2-session week keeps the gym streak (a frequency of 1, 1 session).
  public static let gymGoal = 4  // science: decisions.md 2026-11-23
  public static let gymStreakMin = 2  // science: decisions.md 2026-11-22
  /// Settings → Gym → Gym frequency's choices, sessions a week.
  public static let gymFrequencies = 1...14

  /// Sessions a week that keep the gym streak at this frequency.
  public static func gymStreakMin(frequency: Int) -> Int { min(gymStreakMin, frequency) }

  /// `days` has one entry per session.
  public static func weeklyStreak(_ days: [String], minPerWeek: Int, today: String) -> WeeklyStreak {
    var perWeek: [String: Int] = [:]
    for d in days { perWeek[FoodDay.weekStart(d), default: 0] += 1 }
    let current = FoodDay.weekStart(today)
    let thisWeek = perWeek[current] ?? 0
    let met = thisWeek >= minPerWeek
    var streak = met ? 1 : 0
    var w = FoodDay.addDays(current, -7)
    while (perWeek[w] ?? 0) >= minPerWeek {
      streak += 1
      w = FoodDay.addDays(w, -7)
    }
    return WeeklyStreak(streak: streak, thisWeek: thisWeek, thisWeekMet: met)
  }

  /// Consecutive days ending today (or yesterday while today is empty).
  public static func dailyStreak(_ days: [String], today: String) -> Int {
    let set = Set(days)
    var d = set.contains(today) ? today : FoodDay.addDays(today, -1)
    var streak = 0
    while set.contains(d) {
      streak += 1
      d = FoodDay.addDays(d, -1)
    }
    return streak
  }

  /// Two records are one workout when they start within this many minutes,
  /// or overlap by at least this share of the shorter one (method).
  public static let sameWorkoutStartMin = 15.0  // science: decisions.md 2026-12-06
  public static let sameWorkoutOverlap = 0.5  // science: decisions.md 2026-12-06

  /// Starts within 15 min, or overlapping by ≥ 50 % of the shorter one.
  public static func sameWorkout(_ a: TimedActivity, _ b: TimedActivity) -> Bool {
    let aStart = parseMs(a.startedAt) ?? .nan
    let bStart = parseMs(b.startedAt) ?? .nan
    if abs(aStart - bStart) <= sameWorkoutStartMin * 60_000 { return true }
    let aEnd = aStart + a.durationS * 1000
    let bEnd = bStart + b.durationS * 1000
    let overlap = min(aEnd, bEnd) - max(aStart, bStart)
    return overlap > 0 && overlap >= sameWorkoutOverlap * min(a.durationS, b.durationS) * 1000
  }

  private static let priority = ["apple_health": 0, "manual": 1, "oura": 2]

  /// One record per real workout, Watch > manual > Oura; by start.
  public static func dedupeWorkouts(_ items: [TimedActivity]) -> [TimedActivity] {
    let sorted = items.enumerated().sorted { x, y in
      let (a, b) = (x.element, y.element)
      let (pa, pb) = (priority[a.source] ?? 3, priority[b.source] ?? 3)
      if pa != pb { return pa < pb }
      if a.startedAt != b.startedAt { return a.startedAt < b.startedAt }
      return x.offset < y.offset
    }.map(\.element)
    var kept: [TimedActivity] = []
    for w in sorted where !kept.contains(where: { sameWorkout($0, w) }) { kept.append(w) }
    return kept.enumerated().sorted { x, y in
      x.element.startedAt != y.element.startedAt ? x.element.startedAt < y.element.startedAt : x.offset < y.offset
    }.map(\.element)
  }

  /// Gym = only the sessions logged in Specimen (Apple Health plan 21; recorded
  /// strength workouts on days without a logged session no longer count);
  /// runs = runs, each counted
  /// once (the caller leaves the Watch's out until the Run tab).
  public static func activityTimes(sessions: [String], runs: [TimedActivity]) -> (sessions: [String], runs: [String]) {
    (sessions, dedupeWorkouts(runs).map(\.startedAt))
  }

  /// The HRV average's nights, and the fewest it needs.
  public static let hrvAverageDays = 14  // science: decisions.md 2026-11-22
  /// Plews 2014: 3 values a week give a valid weekly mean, so 6 in the 14 days.
  public static let hrvAverageMin = 6  // science: decisions.md 2026-12-06

  /// Mean HRV of the 14 nights before, same source, marked and unknown nights left out.
  public static func hrvAverageBefore(_ nights: [Night], _ night: Night, days: Int = hrvAverageDays) -> Double? {
    let from = FoodDay.addDays(night.day, -days)
    let v = Marks.withoutMarked(
      nights.filter { $0.source == night.source && $0.day < night.day && $0.day >= from && $0.hrv != nil && !$0.unknown }
    ) { $0.mark }.map { $0.hrv! }
    return v.count >= hrvAverageMin ? v.reduce(0, +) / Double(v.count) : nil
  }

  /// Minutes from the last meal to bed (nil if either is unknown or negative).
  public static func mealToBedMinutes(_ lastMeal: String?, _ bedtimeStart: String?) -> Double? {
    guard let lastMeal, let bedtimeStart, let a = parseMs(lastMeal), let b = parseMs(bedtimeStart) else { return nil }
    let m = (b - a) / 60_000
    return m.isFinite && m >= 0 ? jsRound(m) : nil
  }

  /// Why there's no night, with or without Oura.
  public static func missingNightText(oura: Bool) -> String {
    oura ? "No Oura data for last night yet. Open the Oura app to sync." : "Connect Oura in Settings for sleep and HRV."
  }

  /// What a sleep feature needs, with or without Oura.
  public static func needsSleepText(oura: Bool, what: String) -> String {
    oura ? "\(what) needs more nights of sleep data." : "\(what) needs sleep data: connect Oura in Settings."
  }

  /// Whether the profile has what maintenance needs.
  public static func profileComplete(_ p: ProfileBasics) -> Bool { p.complete }
}

// MARK: - The weekly review

/// The last completed Monday–Sunday week (Today on Mondays).
public struct WeeklyReview: Sendable, Equatable {
  public struct Alcohol: Sendable, Equatable { public let standardDrinks: Double; public let days: Int }
  public struct Nicotine: Sendable, Equatable {
    public let units: Double
    /// `units` by product and unit, the most first (2026-11-24).
    public let byUnit: [Format.UnitCount]
    public let days: Int
  }
  public struct Caffeine: Sendable, Equatable { public let avgMg: Double; public let days: Int }
  public let week: Int
  public let from: String
  public let to: String
  public let daysLogged: Int
  public let avgKcal: Double?
  public let kcalTarget: Double?
  public let avgProtein: Double?
  public let proteinTarget: Double?
  public let weightChangeKg: Double?
  public let gym: Int
  public let runs: Int
  public let avgSleep: Double?
  public let avgAsleepMin: Double?
  public let avgHrv: Double?
  public let hrvSource: Device?
  /// Nil when last week had no photo day.
  public let photos: Bool?
  /// Nil without the Substances tab.
  public let alcohol: Alcohol?
  public let nicotine: Nicotine?
  public let caffeine: Caffeine?
  /// Days of the week marked not logged for substances; the totals are of
  /// what was logged (0 without the Substances tab).
  public var substancesNotLogged = 0
}

extension Today {
  /// Monday of last week (calendar days).
  public static func lastWeekMonday(_ today: String) -> String { FoodDay.addDays(FoodDay.weekStart(today), -7) }

  public static func weeklyReview(
    today: String, days: [String: DaySummary], goal: (String) -> Double?, proteinTarget: Double?, trend: [TrendPoint],
    sessions: [String], runs: [String], nights: [Night], hrvSource: Device?, photos: Bool?,
    substances: [String: DaySubstances]?, substancesNotLogged: Set<String> = []
  ) -> WeeklyReview {
    let from = lastWeekMonday(today)
    let to = FoodDay.addDays(from, 6)
    let w = Nutrition.summarizeWeek(days, from, goal: goal)
    let tEnd = WeightTrend.on(trend, to)?.trend
    let tStart = WeightTrend.on(trend, FoodDay.addDays(from, -1))?.trend
    func inWeek(_ iso: String) -> Bool {
      guard let d = Timestamp.parse(iso).map({ FoodDay.dayKey($0) }) else { return false }
      return d >= from && d <= to
    }
    // Nights are dated by the wake-up day: Monday night wakes on Tuesday.
    let ns = nights.filter { $0.day > from && $0.day <= FoodDay.addDays(to, 1) }
    func avg(_ f: (Night) -> Double?) -> Double? { Stats.mean(ns.compactMap(f)) }
    let week = (0..<7).map { substances?[FoodDay.addDays(from, $0)] }
    func total(_ k: KeyPath<DaySubstances, Double>) -> Double { week.reduce(0) { $0 + ($1?[keyPath: k] ?? 0) } }
    func count(_ k: KeyPath<DaySubstances, Double>) -> Int { week.filter { ($0?[keyPath: k] ?? 0) > 0 }.count }
    let has = substances != nil
    let caffeineDays = count(\.caffeineMg)
    return WeeklyReview(
      week: FoodDay.isoWeek(from), from: from, to: to, daysLogged: w.range.daysLogged, avgKcal: w.range.avgKcal,
      kcalTarget: w.weeklyTarget.map { $0 / 7 }, avgProtein: w.range.avgProtein, proteinTarget: proteinTarget,
      weightChangeKg: tEnd.flatMap { e in tStart.map { e - $0 } },
      gym: sessions.filter(inWeek).count, runs: runs.filter(inWeek).count,
      avgSleep: avg(\.sleepScore), avgAsleepMin: avg { $0.asleepS.map { $0 / 60 } },
      avgHrv: avg { $0.source == hrvSource ? $0.hrv : nil }, hrvSource: hrvSource, photos: photos,
      alcohol: has ? .init(standardDrinks: HealthCore.Alcohol.standardDrinks(total(\.alcoholG)), days: count(\.alcoholG)) : nil,
      nicotine: has
        ? .init(
          units: total(\.nicotineUnits), byUnit: Format.UnitCount.merged(week.map { $0?.nicotineByUnit ?? [] }),
          days: count(\.nicotineUnits)) : nil,
      caffeine: has ? .init(avgMg: caffeineDays > 0 ? total(\.caffeineMg) / Double(caffeineDays) : 0, days: caffeineDays) : nil,
      substancesNotLogged: has ? UnknownNights.days(substancesNotLogged, from: from, to: to) : 0)
  }
}
