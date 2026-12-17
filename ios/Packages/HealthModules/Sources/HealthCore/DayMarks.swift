// A day marked not logged, for food, for substances or both
// (docs/skip-day-plan.md): which days are unknown, the days a from–to pick
// covers, the 30-days-ahead limit, and what a food mark does to the day's
// counting. What was logged on a marked day stays as entered; it is only
// not counted.
import Foundation

/// One marked day as stored (`local_day_marks`); at least one flag is set.
public struct DayMarkRow: Sendable, Equatable, Codable {
  public let day: String
  public let food: Bool
  public let substances: Bool
  public init(day: String, food: Bool, substances: Bool) {
    self.day = day
    self.food = food
    self.substances = substances
  }
}

public enum DayMarks {
  /// The latest day a mark can be set on, in days after today (your
  /// answer 4a, 2026-11-28; a limit for picking days, not a science number).
  public static let maxDaysAhead = 30

  /// Why a mark isn't saved. The words are the save's red line.
  public enum Refusal: Error, Equatable, CustomStringConvertible {
    case nothingMarked, notADay, fromAfterTo, tooFarAhead
    public var description: String {
      switch self {
      case .nothingMarked: "Choose food, substances or both."
      case .notADay: "Not a day."
      case .fromAfterTo: "The first day is after the last."
      case .tooFarAhead: "Up to \(maxDaysAhead) days ahead."
      }
    }
  }

  /// Days marked not logged for food.
  public static func foodDays(_ rows: [DayMarkRow]) -> Set<String> { Set(rows.filter(\.food).map(\.day)) }

  /// Days marked not logged for substances: the night after each is unknown (step 2).
  public static func substanceDays(_ rows: [DayMarkRow]) -> Set<String> { Set(rows.filter(\.substances).map(\.day)) }

  /// "yyyy-MM-dd" and a real date (2026-02-30 isn't one).
  public static func isDay(_ s: String) -> Bool {
    guard s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return false }
    return FoodDay.addDays(s, 0) == s
  }

  /// The days a from–to pick covers, both ends included, or why it can't be
  /// saved. `today` is the calendar day the mark is made on.
  public static func days(from: String, to: String, food: Bool, substances: Bool, today: String) throws -> [String] {
    guard food || substances else { throw Refusal.nothingMarked }
    guard isDay(from), isDay(to) else { throw Refusal.notADay }
    guard from <= to else { throw Refusal.fromAfterTo }
    guard to <= FoodDay.addDays(today, maxDaysAhead) else { throw Refusal.tooFarAhead }
    var out: [String] = []
    var d = from
    while d <= to {
      out.append(d)
      d = FoodDay.addDays(d, 1)
    }
    return out
  }


  /// The one filter for readers that never pass through `summarizeDays`:
  /// a food-marked day's entries are left out.
  public static func counted<T>(_ list: [T], day: KeyPath<T, String>, without foodMarked: Set<String>) -> [T] {
    foodMarked.isEmpty ? list : list.filter { !foodMarked.contains($0[keyPath: day]) }
  }

  /// `Nutrition.summarizeDays` with food-marked days not counted: such a
  /// day keeps its totals (Food still shows what was logged on it) but is
  /// not logged and not fasted, so ranges, averages and maintenance skip it.
  public static func countedDays(_ entries: [EntryLike], fasted: Set<String>, foodMarked: Set<String>) -> [String: DaySummary] {
    var days = Nutrition.summarizeDays(entries, fasted: fasted.subtracting(foodMarked))
    for d in foodMarked {
      guard let s = days[d] else { continue }
      days[d] = DaySummary(
        day: s.day, totals: s.totals, entryCount: s.entryCount, window: s.window, logged: false, hasMeal: s.hasMeal,
        fasted: false, alcoholG: s.alcoholG)
    }
    return days
  }
}
