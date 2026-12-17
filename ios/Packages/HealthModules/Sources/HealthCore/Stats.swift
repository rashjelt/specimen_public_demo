// Small statistics helpers and the instant helpers
// the metrics share. They work in milliseconds since 1970, as the
// fixtures' formulas did.
import Foundation

public enum Stats {
  public static let dayMs = 86_400_000.0
  public static let hourMs = 3_600_000.0
  public static let minuteMs = 60_000.0

  public static func sum(_ xs: [Double]) -> Double { xs.reduce(0, +) }

  /// Arithmetic mean; nil for an empty list.
  public static func mean(_ xs: [Double]) -> Double? { xs.isEmpty ? nil : sum(xs) / Double(xs.count) }

  /// Median; nil for an empty list.
  public static func median(_ xs: [Double]) -> Double? {
    guard !xs.isEmpty else { return nil }
    let s = xs.sorted()
    let m = s.count >> 1
    return s.count % 2 == 1 ? s[m] : (s[m - 1] + s[m]) / 2
  }

  /// Sample standard deviation (n − 1); 0 for fewer than 2 values.
  public static func sd(_ xs: [Double]) -> Double {
    guard xs.count >= 2 else { return 0 }
    let m = sum(xs) / Double(xs.count)
    return (xs.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(xs.count - 1)).squareRoot()
  }
}

/// Milliseconds since 1970, as JavaScript's Date.parse gives them.
public func epochMs(_ d: Date) -> Double { (d.timeIntervalSince1970 * 1000).rounded() }

/// An instant from milliseconds since 1970.
public func dateFromMs(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

/// Date.parse of a stored timestamp, in ms; nil when it doesn't parse.
public func parseMs(_ iso: String) -> Double? { FastTime.parseMs(iso) ?? Timestamp.parse(iso).map(epochMs) }

/// `new Date(ms).toISOString()`: UTC with milliseconds ("2026-11-08T10:00:00.000Z").
/// The milliseconds come from the whole number, not the formatter (which
/// truncates the double: …02.123 became .122).
public func isoString(ms: Double) -> String {
  let whole = Int64(ms.rounded(.down))
  if let fast = FastTime.isoString(wholeMs: whole) { return fast }
  let (s, milli) = (whole - ((whole % 1000) + 1000) % 1000, ((whole % 1000) + 1000) % 1000)
  let base = Date(timeIntervalSince1970: Double(s) / 1000).formatted(Date.ISO8601FormatStyle())
  return "\(base.dropLast()).\(String(format: "%03lld", milli))Z"
}

extension FoodDay {
  /// Monday of the day's week.
  public static func weekStart(_ day: String) -> String {
    addDays(day, -weekdayIndex(day))
  }

  /// 0 = Monday … 6 = Sunday.
  public static func weekdayIndex(_ day: String) -> Int {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    let date = Timestamp.parse("\(day)T00:00:00Z")!
    return (c.component(.weekday, from: date) + 5) % 7  // Sunday = 1
  }

  /// Local wall time on a day → the instant.
  /// A time that doesn't exist (the spring change) resolves forward.
  public static func instant(_ day: String, _ hh: Int, _ mm: Int, timeZone: TimeZone = timeZone) -> Date {
    dateFromMs(zonedToUtcMs(day, hh, mm, timeZone: timeZone))
  }
}
