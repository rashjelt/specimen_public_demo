// The daily calorie goal (Energy.swift has the rest): goal = baseline + the
// food day's activity − deficit, Food → Goal's rows and Activity's parts,
// and the day's goal snapshot. Checked against the fixed cases in
// ios/Fixtures/web-logic.json (GoalFixtureTests).
import Foundation

extension Energy {
  // MARK: Calorie goal

  public static let defaultDeficit = 300.0  // science: decisions.md 2026-11-22
  /// Largest deficit, and largest surplus (a negative deficit), in kcal/day.
  public static let maxDeficit = 1000.0

  /// The signed setting: −1000 (surplus) … 1000 (deficit), whole kcal.
  public static func clampDeficit(_ n: Double) -> Double { min(maxDeficit, max(-maxDeficit, jsRound(n))) }

  /// Which way the goal leaves maintenance. The phone's number pad has no
  /// minus key, so Food → Goal picks the direction and types the amount.
  public enum GoalDirection: String, Sendable, CaseIterable {
    case deficit, maintain, surplus
    /// The direction of a signed deficit (negative = a surplus).
    public init(deficit: Double) { self = deficit > 0 ? .deficit : deficit < 0 ? .surplus : .maintain }
    /// The signed deficit for an amount in this direction (maintain = 0).
    public func deficit(_ amount: Double) -> Double {
      switch self {
      case .deficit: amount
      case .maintain: 0
      case .surplus: -amount
      }
    }
  }

  public static func goalModel(_ m: Maintenance?, fixedDailyKcal: Double?, deficit: Double) -> GoalModel? {
    if let m {
      return .maintenance(
        resting: m.resting.kcal, correction: m.correction, deficit: clampDeficit(deficit), ofGoal: m.digestionFromEaten)
    }
    return fixedDailyKcal.map { .fixed(dailyKcal: $0) }
  }

  private static func round10(_ n: Double) -> Double { jsRound(n / 10) * 10 }

  /// A day's goal from the day's active kcal so far (nil activity = no data yet).
  public static func dayGoal(_ model: GoalModel?, activeKcal: Double?) -> DayGoal? {
    guard let model else { return nil }
    switch model {
    case .fixed(let k):
      return DayGoal(baseline: k, activity: 0, deficit: 0, total: k)
    case .maintenance(let resting, let correction, let deficit, let ofGoal):
      let activity = max(0, jsRound(activeKcal ?? 0))
      // ofGoal: burn = resting + activity + learned + 10 % of the goal, and
      // goal = burn − deficit, so goal = (resting + activity + learned − deficit) / 0.9.
      let burn = ofGoal ? withTef(resting + activity + correction - deficit) + deficit : withTef(resting + activity) + correction
      let baseline = round10(burn - activity)
      return DayGoal(baseline: baseline, activity: activity, deficit: deficit, total: baseline + activity - deficit)
    }
  }

  public static func activeByDay(_ activity: [DayActivity]) -> [String: Double] {
    var out: [String: Double] = [:]
    for a in activity { if let k = a.activeKcal { out[a.day] = k } }
    return out
  }

  /// What a past day burned with digestion from what was eaten (`ofGoal`
  /// only; nil otherwise): resting + activity + learned + 10 % of `eaten`.
  public static func dayBurn(_ model: GoalModel?, activeKcal: Double?, eaten: Double) -> Double? {
    guard case .maintenance(let resting, let correction, _, true) = model else { return nil }
    return resting + max(0, jsRound(activeKcal ?? 0)) + correction + tefShare * eaten
  }

  /// Food → Goal's rows (the iPhone, 2026-11-18): resting with its
  /// digestion and the learned part as on Insights, activity with its
  /// digestion, maintenance at that activity, and how much less to eat for
  /// the deficit (negative: more, for a surplus): the deficit ÷ 0,9, since
  /// eating less also digests less. The goal's rounding to 10 lands in the
  /// activity row (the resting row without activity), so the rows add up.
  public struct GoalRows: Sendable, Equatable {
    public let resting: Double
    public let learned: Double
    public let activity: Double
    public let maintenance: Double
    public let eatLess: Double
  }

  public static func goalRows(_ g: DayGoal, _ m: Maintenance) -> GoalRows {
    let learned = m.learnedRow
    let eatLess = jsRound(withTef(g.deficit))
    let maintenance = g.total + eatLess
    if g.activity > 0 {
      let resting = m.restingRow
      return GoalRows(
        resting: resting, learned: learned, activity: maintenance - resting - learned, maintenance: maintenance,
        eatLess: eatLess)
    }
    return GoalRows(
      resting: maintenance - learned, learned: learned, activity: 0, maintenance: maintenance, eatLess: eatLess)
  }

  /// One line of Food → Goal → Activity's parts.
  public struct ActivityPart: Sendable, Equatable {
    public let label: String
    public let kcal: Double
  }

  /// Food → Goal → Activity's parts (2026-11-21): the device's number, the
  /// ring's gaps, the gym from the log in place of the device's count, the
  /// night out, digestion, and the goal's own rounding (`rowKcal` minus
  /// the activity with its digestion), adding up to `rowKcal` (`goalRows`'
  /// activity). Empty without activity.
  public static func activityParts(_ a: DayActivity?, goal g: DayGoal, rowKcal: Double) -> [ActivityPart] {
    guard let a, rowKcal != 0 else { return [] }
    var exact: [(label: String, kcal: Double)] = [(a.source.label, a.deviceKcal ?? a.activeKcal ?? 0)]
    if let w = a.wear, jsRound(w.filledKcal) != 0 {
      let off = w.minutes - w.wornMinutes
      let time = off < 60 ? "\(Format.metric(jsRound(off))) min" : "\(Format.metric(jsRound(off / 60))) h"
      exact.append(("Ring off \(time), your usual activity", w.filledKcal))
    }
    if let gym = a.gym {
      exact.append(("\(a.source.label)'s count during your gym sessions", -gym.replacedKcal))
      exact.append(("Gym sessions, counted from your sets", gym.kcal))
    }
    if jsRound(a.nightKcal) != 0 {
      exact.append((a.nightKcal < 0 ? "Night out, moved to the night's day" : "Night out, moved from the next morning", a.nightKcal))
    }
    let withDigestion = withTef(g.activity)
    exact.append(("Digestion (\(Format.metric(tefShare * 100)) %)", withDigestion - g.activity))
    exact.append(("Goal rounded to 10 kcal", rowKcal - withDigestion))
    // Each shown whole; the few kcal lost to that go to the parts that
    // rounded most, so the lines add up to the row. A bigger gap isn't
    // hidden: the lines then don't add up.
    var shown = exact.map { jsRound($0.kcal) }
    let gap = rowKcal - shown.reduce(0, +)
    if gap != 0, abs(gap) <= Double(shown.count) {
      let step: Double = gap > 0 ? 1 : -1
      let byLoss = shown.indices.sorted { (exact[$0].kcal - shown[$0]) * step > (exact[$1].kcal - shown[$1]) * step }
      for i in byLoss.prefix(Int(abs(gap))) { shown[i] += step }
    }
    var parts = zip(exact, shown).map { ActivityPart(label: $0.label, kcal: $1) }
    if parts.last?.kcal == 0 { parts.removeLast() }
    return parts
  }

  /// Goal total on a food day; days without activity get the baseline.
  public static func goalFn(model: GoalModel?, activeByDay: [String: Double]) -> (String) -> Double? {
    { day in dayGoal(model, activeKcal: activeByDay[day])?.total }
  }

  public static func goalSnapshot(
    day: String, model: GoalModel?, restingFrom: String?, activity: (activeKcal: Double?, source: String)?, proteinG: Double?
  ) -> GoalSnapshot? {
    guard let model, let g = dayGoal(model, activeKcal: activity?.activeKcal ?? nil) else { return nil }
    let source = activity.flatMap { $0.activeKcal != nil ? $0.source : nil }
    switch model {
    case .fixed:
      return GoalSnapshot(
        day: day, kind: "fixed", total_kcal: jsRound(g.total), baseline_kcal: jsRound(g.baseline), resting_kcal: nil,
        resting_from: nil, digestion_kcal: nil, adjustment_kcal: nil, activity_kcal: g.activity, activity_source: source,
        deficit_kcal: g.deficit, protein_g: proteinG)
    case .maintenance(let resting, let correction, _, let ofGoal):
      let burned = resting + g.activity
      // ofGoal: the rest of the baseline, so the parts add up.
      let digestion = ofGoal ? g.baseline - jsRound(resting) - jsRound(correction) : jsRound(withTef(burned) - burned)
      return GoalSnapshot(
        day: day, kind: "maintenance", total_kcal: jsRound(g.total), baseline_kcal: jsRound(g.baseline),
        resting_kcal: jsRound(resting), resting_from: restingFrom, digestion_kcal: digestion,
        adjustment_kcal: jsRound(correction), activity_kcal: g.activity, activity_source: source,
        deficit_kcal: g.deficit, protein_g: proteinG)
    }
  }
}
