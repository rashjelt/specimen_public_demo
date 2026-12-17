// Marking a day on the phone (docs/skip-day-plan.md step 3): what the sheet
// opens with and what its button does, and when a log on a marked day asks
// first (your answer 5c). The store's own rules are in DayMarks.swift.
import Foundation

/// What a log counts toward: a food entry always food, and substances too
/// when one of its items is a drink, caffeine or a supplement; an intake
/// (calorie-free caffeine, nicotine, a supplement product) substances only.
public struct LogKinds: Sendable, Equatable {
  public let food: Bool
  public let substances: Bool
  public init(food: Bool, substances: Bool) {
    self.food = food
    self.substances = substances
  }

  public static let intake = LogKinds(food: false, substances: true)

  /// A food entry whose items carry these `substance` tags (nil: plain food).
  public static func foodEntry(substances tags: [String?]) -> LogKinds {
    LogKinds(food: true, substances: tags.contains { $0 != nil })
  }
}

/// The sheet's From, To and switches.
public struct DayMarkPick: Sendable, Equatable {
  public var from: String
  public var to: String
  public var food: Bool
  public var substances: Bool
  public init(from: String, to: String, food: Bool, substances: Bool) {
    self.from = from
    self.to = to
    self.food = food
    self.substances = substances
  }
}

/// What the sheet's one button does.
public enum DayMarkSave: Sendable, Equatable {
  /// `setDayMarks` over the range (it refuses what can't be saved).
  case mark(DayMarkPick)
  /// The day the sheet opened on, both switches off: the mark goes.
  case remove(day: String)
}

extension DayMarks {
  /// The mark on one day, if any.
  public static func mark(_ rows: [DayMarkRow], on day: String) -> DayMarkRow? { rows.first { $0.day == day } }

  /// The sheet opened on `day`: a marked day shows its own switches; any
  /// other day starts from the opener's (Food: both on; Substances: food
  /// off, the drawing you chose from, 6B).
  public static func opening(_ rows: [DayMarkRow], day: String, fromSubstances: Bool) -> DayMarkPick {
    if let m = mark(rows, on: day) { return DayMarkPick(from: day, to: day, food: m.food, substances: m.substances) }
    return DayMarkPick(from: day, to: day, food: !fromSubstances, substances: true)
  }

  /// The marked day the pick is on: From and To one day, and that day
  /// marked. Its switches show, and the button can remove it (a day ahead
  /// can't be reached on Food or Substances, only here).
  public static func single(_ pick: DayMarkPick, _ rows: [DayMarkRow]) -> DayMarkRow? {
    pick.from == pick.to ? mark(rows, on: pick.from) : nil
  }

  /// From or To moved: a From past To takes To with it, so the pick stays
  /// a range; landing on one marked day shows that day's switches.
  public static func moving(_ pick: DayMarkPick, from: String? = nil, to: String? = nil, _ rows: [DayMarkRow]) -> DayMarkPick {
    var p = pick
    if let from {
      p.from = from
      if p.to < from { p.to = from }
    }
    if let to { p.to = max(to, p.from) }
    if let m = single(p, rows), p != pick {
      p.food = m.food
      p.substances = m.substances
    }
    return p
  }

  /// The button: on one marked day with both switches off it removes the
  /// mark; everything else is a save (with both off elsewhere, the save's
  /// "Choose food, substances or both.").
  public static func save(_ pick: DayMarkPick, _ rows: [DayMarkRow]) -> DayMarkSave {
    if let m = single(pick, rows), !pick.food, !pick.substances { return .remove(day: m.day) }
    return .mark(pick)
  }

  /// The earliest day the sheet offers: your first log (answer 4a), today
  /// when nothing is logged yet.
  public static func firstDay(firstLog: String?, today: String) -> String {
    guard let f = firstLog, isDay(f) else { return today }
    return min(f, today)
  }

  /// The flags of the day's mark this log would land on, or nil when it
  /// lands on none (no question). `kept`: the flags answered "Keep it not
  /// logged" already, per day, asked once each.
  public static func asks(_ rows: [DayMarkRow], day: String, kinds: LogKinds, kept: [String: LogKinds]) -> LogKinds? {
    guard let m = mark(rows, on: day) else { return nil }
    let k = kept[day] ?? LogKinds(food: false, substances: false)
    let hit = LogKinds(food: m.food && kinds.food && !k.food, substances: m.substances && kinds.substances && !k.substances)
    return hit.food || hit.substances ? hit : nil
  }

  /// "Keep it not logged" answered for `hit` on `day`: the flags not asked again.
  public static func keeping(_ kept: [String: LogKinds], day: String, _ hit: LogKinds) -> [String: LogKinds] {
    var out = kept
    let k = kept[day] ?? LogKinds(food: false, substances: false)
    out[day] = LogKinds(food: k.food || hit.food, substances: k.substances || hit.substances)
    return out
  }

  /// "Count the day again" or a tab's Undo for these flags: the mark the
  /// day keeps, nil when none is left (the row goes).
  public static func countingAgain(_ row: DayMarkRow, _ kinds: LogKinds) -> DayMarkRow? {
    let food = row.food && !kinds.food
    let substances = row.substances && !kinds.substances
    return food || substances ? DayMarkRow(day: row.day, food: food, substances: substances) : nil
  }
}
