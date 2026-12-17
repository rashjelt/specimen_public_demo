// The weight entry's rules and parseDecimal.
import Foundation

public enum WeighIn {
  /// The database's check: 0 < kg < 500.
  public static func isValid(_ kg: Double) -> Bool { kg > 0 && kg < 500 }

  /// The red line for a weight outside `isValid`, the same as the database's refusal.
  public static let outOfRange = "Weight must be between 0 and 500 kg"

  /// The grey number in Body's empty field: the latest weigh-in to one decimal.
  public static func shown(_ kg: Double) -> String { Format.num(kg, 1) }

  /// What a Log weight tap does (the button is always ready, 9c).
  public enum Tap: Equatable, Sendable {
    /// Save this kg. `fromShown`: the grey number, so Undo is offered.
    case log(kg: Double, fromShown: Bool)
    /// Nothing to log: the cursor goes to the field.
    case focusField
    /// The typed text isn't a weight: this red line, the text kept as typed.
    case reject(String)
  }

  /// Log weight's tap (cases: decisions.md 2026-11-24, step 4C, and
  /// 2026-11-25: today having a weigh-in no longer stops it). The grey
  /// number counts only for today, as it is shown (80.64 shows and logs as
  /// 80.6). Days are `FoodDay.dayKey`s; `latestDay` nil when its time
  /// can't be read.
  public static func tap(typed: String, day: String, today: String, latest: (kg: Double, day: String?)?) -> Tap {
    if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      guard let kg = Format.parseDecimal(typed), isValid(kg) else { return .reject(outOfRange) }
      return .log(kg: kg, fromShown: false)
    }
    guard day == today, let latest, latest.day != nil,
      let kg = Format.parseDecimal(shown(latest.kg)), isValid(kg)
    else { return .focusField }
    return .log(kg: kg, fromShown: true)
  }

  /// When a weigh-in for `day` (a calendar day in Helsinki) happened: today
  /// is now; a backfilled day is 10:00 UTC (the same calendar day in
  /// Europe), or the first minute after it no weigh-in of that day has
  /// (`taken`), so a second one for the day is added, not put in place of
  /// the first (the server's upsert is on the time). The trend keeps the
  /// day's earliest, the first one entered.
  public static func measuredAt(day: String, now: Date, taken: [Date] = []) -> String {
    if day == FoodDay.dayKey(now) {
      return now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
    let minutes = Set(taken.map { Int(($0.timeIntervalSince1970 / 60).rounded(.down)) })
    guard let ten = Timestamp.parse("\(day)T10:00:00.000Z") else { return "\(day)T10:00:00.000Z" }
    var at = ten
    // Until 22:00 UTC, still the day in Helsinki.
    while minutes.contains(Int(at.timeIntervalSince1970 / 60)), at < ten.addingTimeInterval(12 * 3600) {
      at.addTimeInterval(60)
    }
    return at.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
  }
}

extension Format {
  /// A decimal typed by the user: dot or comma, the app's own thousands
  /// spaces; nil for anything else. iOS keypads in many regions type a comma.
  public static func parseDecimal(_ s: String) -> Double? {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    // "1 000": a space (also no-break or narrow no-break) between a digit
    // and a group of three digits.
    let thousands = try! NSRegularExpression(pattern: "([0-9])[\\s\\u00a0\\u202f](?=[0-9]{3}(?:[^0-9]|$))")
    t = thousands.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "$1")
    if let comma = t.firstIndex(of: ",") { t.replaceSubrange(comma...comma, with: ".") }
    guard t.wholeMatch(of: /[0-9]*\.?[0-9]+|[0-9]+\./) != nil else { return nil }
    if t.hasSuffix(".") { t.removeLast() }
    if t.hasPrefix(".") { t = "0" + t }
    return Double(t)
  }
}
