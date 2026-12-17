// Body-weight math: one weigh-in per
// calendar day (the earliest), an exponentially weighted moving average
// (alpha 0.1, gap-aware) and the trend's change. Plus the chart's rules.
import Foundation

/// One weigh-in per calendar day ("yyyy-MM-dd" in FoodDay.timeZone).
public struct DailyWeight: Sendable, Equatable, Codable {
  public let date: String
  public let kg: Double
  public init(date: String, kg: Double) {
    self.date = date
    self.kg = kg
  }
}

/// A daily weight with its smoothed trend value.
public struct TrendPoint: Sendable, Equatable, Codable {
  public let date: String
  public let kg: Double
  public let trend: Double
  public init(date: String, kg: Double, trend: Double) {
    self.date = date
    self.kg = kg
    self.trend = trend
  }
}

public enum WeightTrend {
  /// The default smoothing (README → Body weight).
  public static let alpha = 0.1  // science: decisions.md 2026-11-22

  /// Whole days from day key `a` to `b` (b − a), DST-proof; a bad key
  /// counts as day 0.
  public static func daysBetween(_ a: String, _ b: String) -> Int {
    (FoodDay.dayNumber(b) ?? 0) - (FoodDay.dayNumber(a) ?? 0)
  }

  /// One value per calendar day, oldest first; the earliest weigh-in of a
  /// day wins (morning weigh-ins are the consistent ones).
  public static func dailyWeights(
    _ entries: [(measuredAt: Date, kg: Double)], timeZone: TimeZone = FoodDay.timeZone
  ) -> [DailyWeight] {
    var byDay: [String: (t: Date, kg: Double)] = [:]
    for e in entries {
      let date = FoodDay.dayKey(e.measuredAt, timeZone: timeZone)
      if let prev = byDay[date], FastTime.notAfter(prev.t, e.measuredAt) { continue }
      byDay[date] = (e.measuredAt, e.kg)
    }
    return byDay.map { DailyWeight(date: $0.key, kg: $0.value.kg) }.sorted { $0.date < $1.date }
  }

  /// EWMA over daily weights (oldest first). The first trend is the first
  /// weight; after a gap of k days the step is 1 − (1 − alpha)^k, as if the
  /// missed days had the newly measured weight.
  public static func ewma(_ daily: [DailyWeight], alpha: Double = alpha) -> [TrendPoint] {
    var out: [TrendPoint] = []
    var trend: Double?
    var prevDate: String?
    for d in daily {
      if let t = trend, let p = prevDate {
        let gap = max(1, daysBetween(p, d.date))
        let a = 1 - pow(1 - alpha, Double(gap))
        trend = t + a * (d.kg - t)
      } else {
        trend = d.kg
      }
      prevDate = d.date
      out.append(TrendPoint(date: d.date, kg: d.kg, trend: trend!))
    }
    return out
  }

  /// Weigh-ins as stored → one per day → EWMA trend.
  public static func points(
    _ rows: [(measuredAt: Date, kg: Double)], timeZone: TimeZone = FoodDay.timeZone
  ) -> [TrendPoint] {
    ewma(dailyWeights(rows, timeZone: timeZone))
  }

  /// The latest point on or before `day` (points ascending by date).
  public static func on(_ points: [TrendPoint], _ day: String) -> TrendPoint? {
    var v: TrendPoint?
    for p in points {
      if p.date > day { break }
      v = p
    }
    return v
  }

  /// The trend change's span, in days.
  public static let changeDays = 7  // science: decisions.md 2026-11-22

  /// Latest trend minus the trend on the last weigh-in day on or before
  /// (latest − days); nil without data that far back.
  public static func change(_ points: [TrendPoint], days: Int = changeDays) -> Double? {
    guard let latest = points.last else { return nil }
    var base: TrendPoint?
    for p in points {
      if daysBetween(p.date, latest.date) >= days { base = p } else { break }
    }
    return base.map { latest.trend - $0.trend }
  }

  /// "▼ −0.4", "▲ +0.2", or "±0.0" when it rounds to nothing.
  public static func changeLabel(_ n: Double) -> String {
    let s = Format.signed(n, 1)
    return s.hasPrefix("+") ? "▲ \(s)" : s.hasPrefix("−") ? "▼ \(s)" : s
  }

  /// The chart's ranges; 3M is the default.
  public enum Range: String, CaseIterable, Sendable, Identifiable {
    case month = "1M", quarter = "3M", year = "1Y", all = "All"
    public var id: String { rawValue }
    public var days: Int? {
      switch self {
      case .month: 30
      case .quarter: 91
      case .year: 365
      case .all: nil
      }
    }
  }

  /// The points from `today` − range days on.
  public static func inRange(_ points: [TrendPoint], _ range: Range, today: String) -> [TrendPoint] {
    guard let days = range.days else { return points }
    return points.filter { daysBetween($0.date, today) <= days }
  }

  /// Whole-kg y bounds with ½ kg padding and an even span, so the ticks are whole and even.
  public static func yDomain(_ points: [TrendPoint]) -> ClosedRange<Double> {
    let vals = points.flatMap { [$0.kg, $0.trend] }
    guard let lo0 = vals.min(), let hi0 = vals.max() else { return 0...1 }
    let lo = (lo0 - 0.5).rounded(.down)
    var hi = (hi0 + 0.5).rounded(.up)
    if Int(hi - lo) % 2 == 1 { hi += 1 }
    return lo...hi
  }
}
