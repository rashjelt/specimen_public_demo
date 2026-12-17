// Deload hint: volume stayed high
// (last 3 completed weeks ≥ 90 % of the 4 before), strength not progressing
// (median e1RM trend across lifts over 6 weeks), and HRV below your normal
// (Readiness.hrvStatus). Checked by FixtureTests.
import Foundation

public struct DeloadSet: Sendable, Equatable {
  /// The session's start as stored; sets with the same date + exercise are one session.
  public let date: String
  public let exerciseId: String
  public let reps: Double
  public let weightKg: Double
  public let isWarmup: Bool
  public let rir: Double?

  public init(date: String, exerciseId: String, reps: Double, weightKg: Double, isWarmup: Bool, rir: Double?) {
    self.date = date
    self.exerciseId = exerciseId
    self.reps = reps
    self.weightKg = weightKg
    self.isWarmup = isWarmup
    self.rir = rir
  }
}

public struct DeloadResult: Sendable, Equatable {
  public enum Level: String, Sendable { case deload, consider, none }
  public enum Trend: String, Sendable { case progressing, stalled, falling }
  public struct Week: Sendable, Equatable {
    public let start: String
    public let sets: Double
  }
  public struct Volume: Sendable, Equatable {
    /// Working sets per completed week, most recent first.
    public let weeks: [Week]
    public let baseline: Double?
    public let high: Bool?
    public let weeksSinceLighter: Int?
  }
  public struct StrengthTrend: Sendable, Equatable {
    public let pctPerWeek: Double?
    public let lifts: Int
    public let trend: Trend?
  }
  public let level: Level
  public let volume: Volume
  public let strength: StrengthTrend
  /// nil: HRV not checked (no baseline).
  public let hrvBelow: Bool?
}

public enum Deload {
  // The 3-week, 4-week, 90 % volume rule and the 6-week reminder are the
  // app's own method (decisions.md 2026-12-07), set from Bell 2023 and
  // Rogerson 2024, neither of which has such a rule.
  public static let recentWeeks = 3  // science: decisions.md 2026-11-22
  public static let baselineWeeks = 4  // science: decisions.md 2026-11-22
  public static let highShare = 0.9  // science: decisions.md 2026-11-22
  public static let lighterShare = 0.7  // science: decisions.md 2026-11-22
  public static let strengthDays = 42  // science: decisions.md 2026-11-22
  public static let minSessions = 4  // science: decisions.md 2026-11-22
  /// A lift's sessions must span this many days for its trend.
  public static let minSpanDays = 21  // science: decisions.md 2026-11-22
  public static let stallPctPerWeek = 0.5  // science: decisions.md 2026-11-22
  public static let longBlockWeeks = 6  // science: decisions.md 2026-11-22
  /// Lifts with a trend before the median e1RM trend is read.
  public static let minLifts = 2  // science: decisions.md 2026-12-07
  /// Completed weeks of working sets read for the volume check.
  public static let readWeeks = 12  // science: decisions.md 2026-12-07

  /// Least-squares slope of y over x.
  public static func slope(_ points: [(x: Double, y: Double)]) -> Double? {
    guard points.count >= 2 else { return nil }
    let mx = Stats.mean(points.map(\.x))!
    let my = Stats.mean(points.map(\.y))!
    let sxx = points.reduce(0) { $0 + ($1.x - mx) * ($1.x - mx) }
    if sxx == 0 { return nil }
    return points.reduce(0) { $0 + ($1.x - mx) * ($1.y - my) } / sxx
  }

  /// Each stored time's day, worked out once: a workout's sets share its
  /// time, so 13 weeks of sets are a few dozen parses, not thousands
  /// (2026-11-12).
  struct DayCache {
    let timeZone: TimeZone
    private var days: [String: String?] = [:]
    init(_ timeZone: TimeZone) { self.timeZone = timeZone }
    mutating func day(_ date: String) -> String? {
      if let d = days[date] { return d }
      let d = Timestamp.parse(date).map { FoodDay.dayKey($0, timeZone: timeZone) }
      days[date] = d
      return d
    }
  }

  /// Median e1RM trend across lifts, in % of each lift's mean per week.
  public static func strengthTrend(_ sets: [DeloadSet], today: String, timeZone: TimeZone = FoodDay.timeZone)
    -> DeloadResult.StrengthTrend
  {
    let from = FoodDay.addDays(today, -strengthDays)
    // exercise → session date → sets, in first-seen order (as the fixtures expect).
    var exOrder: [String] = []
    var sessions: [String: (order: [String], sets: [String: [DeloadSet]])] = [:]
    var days = DayCache(timeZone)
    for s in sets {
      guard let day = days.day(s.date), day >= from else { continue }
      if sessions[s.exerciseId] == nil {
        exOrder.append(s.exerciseId)
        sessions[s.exerciseId] = ([], [:])
      }
      if sessions[s.exerciseId]!.sets[s.date] == nil { sessions[s.exerciseId]!.order.append(s.date) }
      sessions[s.exerciseId]!.sets[s.date, default: []].append(s)
    }
    var trends: [Double] = []
    for ex in exOrder {
      let e = sessions[ex]!
      let pts: [(x: Double, y: Double)] = e.order.compactMap { date in
        let list = e.sets[date]!.map { MetricSet(reps: $0.reps, weightKg: $0.weightKg, isWarmup: $0.isWarmup, rir: $0.rir) }
        guard let v = Strength.sessionE1rm(list), let ms = parseMs(date) else { return nil }
        return (ms / Stats.dayMs, v)
      }
      if pts.count < minSessions { continue }
      let span = pts.map(\.x).max()! - pts.map(\.x).min()!
      if span < Double(minSpanDays) { continue }
      guard let k = slope(pts) else { continue }
      trends.append(k * 7 / Stats.mean(pts.map(\.y))! * 100)
    }
    if trends.count < minLifts { return .init(pctPerWeek: nil, lifts: trends.count, trend: nil) }
    let pct = Stats.median(trends)!
    let trend: DeloadResult.Trend = pct >= stallPctPerWeek ? .progressing : pct <= -stallPctPerWeek ? .falling : .stalled
    return .init(pctPerWeek: pct, lifts: trends.count, trend: trend)
  }

  /// Working sets per completed Monday–Sunday week, most recent first, from
  /// the first week with data.
  public static func weeklySets(_ sets: [DeloadSet], today: String, timeZone: TimeZone = FoodDay.timeZone, weeks: Int = readWeeks)
    -> [DeloadResult.Week]
  {
    var counts: [String: Double] = [:]
    var first: String?
    var days = DayCache(timeZone)
    var weekStarts: [String: String] = [:]
    for s in sets {
      guard let d = days.day(s.date) else { continue }
      if first == nil || d < first! { first = d }
      if s.isWarmup { continue }
      let week = weekStarts[d] ?? FoodDay.weekStart(d)
      weekStarts[d] = week
      counts[week, default: 0] += 1
    }
    var out: [DeloadResult.Week] = []
    let last = FoodDay.addDays(FoodDay.weekStart(today), -7)
    for i in 0..<weeks {
      let start = FoodDay.addDays(last, -7 * i)
      guard let first, FoodDay.addDays(start, 6) >= first else { break }
      out.append(.init(start: start, sets: counts[start] ?? 0))
    }
    return out
  }

  public static func hint(sets: [DeloadSet], today: String, timeZone: TimeZone = FoodDay.timeZone, hrv: HrvStatus?)
    -> DeloadResult
  {
    let weeks = weeklySets(sets, today: today, timeZone: timeZone)
    let need = recentWeeks + baselineWeeks
    var baseline: Double?
    var high: Bool?
    if weeks.count >= need {
      let b = Stats.mean(weeks[recentWeeks..<need].map(\.sets))!
      baseline = b
      high = b > 0 && weeks[0..<recentWeeks].allSatisfy { $0.sets >= highShare * b }
    }
    var weeksSinceLighter: Int?
    var i = 0
    while i + baselineWeeks < weeks.count {
      let prev = Stats.mean(weeks[(i + 1)..<(i + 1 + baselineWeeks)].map(\.sets))!
      if weeks[i].sets == 0 || weeks[i].sets < lighterShare * prev {
        weeksSinceLighter = i
        break
      }
      weeksSinceLighter = i + 1
      i += 1
    }
    let strength = strengthTrend(sets, today: today, timeZone: timeZone)
    let below = hrv.map { $0.trend == .below }
    let notProgressing = strength.trend == .stalled || strength.trend == .falling
    var level = DeloadResult.Level.none
    if high == true && notProgressing {
      if below == true {
        level = .deload
      } else if below == nil {
        level = .consider
      } else if (weeksSinceLighter ?? 0) >= longBlockWeeks {
        level = .consider
      }
    }
    return DeloadResult(
      level: level, volume: .init(weeks: weeks, baseline: baseline, high: high, weeksSinceLighter: weeksSinceLighter),
      strength: strength, hrvBelow: below)
  }
}
