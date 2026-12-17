// Food's Week and Month figures (FoodRangeViews lays them out): the month
// so far against its goal, a range's goal per day, the goal without
// activity and the earlier weeks or months compared. Not `FoodRange`: the
// app's Day · Week · Month picker has that name.
import Foundation

public enum FoodRangeFigures {
  /// The month's days up to today and their goal.
  public struct MonthSoFar: Sendable, Equatable {
    /// The month's days up to and including today (all of a past month's).
    public let elapsed: Int
    /// The sum of those days' goals, each with its own activity; nil when
    /// one of them has no goal.
    public let goalSoFar: Double?
  }

  /// Only the elapsed part of the current month counts toward its goal
  /// (unlogged days count as 0 kcal against it).
  public static func monthSoFar(_ m: RangeSummary, today: String) -> MonthSoFar {
    let soFar = m.days.filter { $0.day <= today }
    let goals = soFar.compactMap(\.target)
    return MonthSoFar(elapsed: soFar.count, goalSoFar: goals.count == soFar.count ? Stats.sum(goals) : nil)
  }

  /// The range's goal per day: its whole goal over all its days; nil
  /// without a goal for every day.
  public static func dailyTarget(_ r: RangeSummary) -> Double? {
    r.days.isEmpty ? nil : r.rangeTarget.map { $0 / Double(r.days.count) }
  }

  /// Average kcal per logged day minus the goal per day ("vs goal").
  public static func vsGoal(_ r: RangeSummary) -> Double? {
    dailyTarget(r).flatMap { t in r.avgKcal.map { $0 - t } }
  }

  /// The goal without activity: a day so far ahead no activity reaches it
  /// (the week chart's dashed line).
  public static func goalWithoutActivity(_ goal: (String) -> Double?) -> Double? { goal(farFuture) }
  static let farFuture = "9999-12-31"

  /// The first day Food compares from: the viewed month and 5 before it,
  /// and at least 9 weeks.
  public static func comparedFrom(_ day: String) -> String {
    min(FoodDay.monthStart(FoodDay.addMonths(day, -5)), FoodDay.addDays(FoodDay.weekStart(day), -56))
  }

  /// The viewed week and the earlier ones with logs back to
  /// `comparedFrom(day)`'s week, newest first.
  public static func weeks(_ days: [String: DaySummary], _ w: WeekSummary, day: String, goal: (String) -> Double?)
    -> [WeekSummary]
  {
    let from = FoodDay.weekStart(comparedFrom(day))
    var out: [WeekSummary] = []
    var s = w.weekStart
    while s >= from {
      let x = Nutrition.summarizeWeek(days, s, goal: goal)
      if x.range.daysLogged > 0 || s == w.weekStart { out.append(x) }
      s = FoodDay.addDays(s, -7)
    }
    return out
  }

  /// The viewed month and the earlier ones with logs back to
  /// `comparedFrom(day)`'s month, newest first.
  public static func months(_ days: [String: DaySummary], _ m: RangeSummary, day: String, goal: (String) -> Double?)
    -> [RangeSummary]
  {
    let from = FoodDay.monthStart(comparedFrom(day))
    var out: [RangeSummary] = []
    var s = m.from
    while s >= from {
      let x = Nutrition.summarizeMonth(days, s, goal: goal)
      if x.daysLogged > 0 || s == m.from { out.append(x) }
      s = FoodDay.addMonths(s, -1)
    }
    return out
  }
}
