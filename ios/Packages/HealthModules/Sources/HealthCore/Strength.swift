// Workout math: Epley e1RM with reps + RIR, volume load, the top set and the
// 7-day vs 8–21-day comparison (the double-progression hint was removed
// 2026-11-12). Checked
// by FixtureTests.
import Foundation

/// One logged set as the metrics see it.
public struct MetricSet: Sendable, Equatable, Codable {
  public var reps: Double
  public var weightKg: Double
  public var isWarmup: Bool
  /// Reps in reserve, when logged.
  public var rir: Double?

  public init(reps: Double, weightKg: Double, isWarmup: Bool, rir: Double? = nil) {
    self.reps = reps
    self.weightKg = weightKg
    self.isWarmup = isWarmup
    self.rir = rir
  }
}

/// Which sets an e1RM counts. `.phone` (your rule 2026-12-07): reps done +
/// RIR (2 when not logged) ≤ `e1rmMaxReps`, since Epley strays further from
/// failure. `.web`: reps done ≤ `e1rmMaxReps`, kept for the web fixture.
public enum E1rmRule: Sendable, Equatable {
  case phone
  case web
}

public enum Strength {
  /// Epley is unreliable at high reps: e1RM only from sets of ≤ 12 reps
  /// (reps + RIR under `E1rmRule.phone`).
  public static let e1rmMaxReps = 12.0  // science: decisions.md 2026-12-07

  /// Epley's reps divisor: weight × (1 + reps / 30).
  public static let epleyRepsDivisor = 30.0  // science: decisions.md 2026-11-21
  public static func epley(_ weightKg: Double, _ reps: Double) -> Double { weightKg * (1 + reps / epleyRepsDivisor) }

  /// RIR a working set without one counts as (2026-11-10), so it isn't read
  /// as taken to failure.
  public static let assumedRir = 2.0  // science: decisions.md 2026-11-21

  /// Reps done + RIR (2 on a working set without one).
  public static func repsToFailure(_ s: MetricSet) -> Double { s.reps + (s.rir ?? (s.isWarmup ? 0 : assumedRir)) }

  /// Warm-ups never count toward any metric.
  public static func workingSets(_ sets: [MetricSet]) -> [MetricSet] { sets.filter { !$0.isWarmup } }

  /// Σ reps × kg over working sets, × the exercise's `Equipment.loadFactor`
  /// (2 for a pair of dumbbells).
  public static func volumeLoad(_ sets: [MetricSet], factor: Double = 1) -> Double {
    workingSets(sets).reduce(0) { $0 + $1.reps * $1.weightKg } * factor
  }

  /// The best Epley e1RM among working sets with a weight and at least one
  /// rep, capped at 12 by the rule's count.
  public static func sessionE1rm(_ sets: [MetricSet], rule: E1rmRule = .phone) -> Double? {
    let eligible = workingSets(sets).filter {
      $0.reps >= 1 && $0.weightKg > 0 && (rule == .web ? $0.reps : repsToFailure($0)) <= e1rmMaxReps
    }
    return eligible.map { epley($0.weightKg, repsToFailure($0)) }.max()
  }

  /// Heaviest working set with a weight.
  public static func topSetWeight(_ sets: [MetricSet]) -> Double? {
    workingSets(sets).filter { $0.weightKg > 0 }.map(\.weightKg).max()
  }
}

/// A metric per session, for the rolling comparison.
public struct SessionValue: Sendable, Equatable {
  public let date: Date
  public let value: Double?
  public init(date: Date, value: Double?) {
    self.date = date
    self.value = value
  }
}

public struct Comparison: Sendable, Equatable, Codable {
  public enum Direction: String, Sendable, Codable { case up, down, flat }
  public let current: Double?
  public let last7: Double?
  public let prev8to21: Double?
  public let changePct: Double?
  public let direction: Direction?
}

extension Strength {
  /// The comparison's spans: the last 7 days against the days before them,
  /// back to 21.
  public static let trendDays = (recent: 7.0, total: 21.0)  // science: decisions.md 2026-12-07
  /// A change within ±5 % reads as flat (the change is in %).
  public static let flatPct = 5.0  // science: decisions.md 2026-12-08

  /// The last 7 days against the 14 days before them, plus the latest
  /// session's value.
  public static func compareBlocks(_ sessions: [SessionValue], refDate: Date = Date()) -> Comparison {
    let ref = epochMs(refDate)
    var current: Double?
    var currentAge = Double.infinity
    var last7: [Double] = []
    var prev: [Double] = []
    for s in sessions {
      guard let v = s.value else { continue }
      let age = ref - epochMs(s.date)
      if age < 0 { continue }
      if age < currentAge {
        current = v
        currentAge = age
      }
      if age < trendDays.recent * Stats.dayMs {
        last7.append(v)
      } else if age < trendDays.total * Stats.dayMs {
        prev.append(v)
      }
    }
    let l = Stats.mean(last7)
    let p = Stats.mean(prev)
    var changePct: Double?
    var direction: Comparison.Direction?
    if let l, let p, p != 0 {
      let c = (l - p) / p * 100
      changePct = c
      direction = c > flatPct ? .up : c < -flatPct ? .down : .flat
    }
    return Comparison(current: current, last7: l, prev8to21: p, changePct: changePct, direction: direction)
  }
}
