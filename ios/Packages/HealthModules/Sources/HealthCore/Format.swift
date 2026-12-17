// Display formatting: English words, Finnish
// conventions (no-break space thousands, "−" minus, decimal point, 24 h,
// day.month. dates), always in FoodDay.timeZone. Numbers round as Intl and
// Math.round do (JSNumber.swift), never with NumberFormatter; every case is
// checked by FixtureTests (ios/Fixtures/web-logic.json).
import Foundation

public enum Format {
  /// Intl's fi-FI group separator.
  static let group = "\u{a0}"

  /// fi-FI with a decimal point, between `min` and `max` decimals.
  static func fmt(_ n: Double, min: Int, max: Int) -> String {
    var (whole, fraction) = DecimalDigits(abs(n)).fixed(max)
    while fraction.count > min, fraction.hasSuffix("0") { fraction.removeLast() }
    // Groups of three from the right.
    var grouped = ""
    for (i, c) in whole.enumerated() {
      if i > 0, (whole.count - i) % 3 == 0 { grouped += group }
      grouped.append(c)
    }
    let sign = n.sign == .minus ? "−" : ""
    return sign + grouped + (fraction.isEmpty ? "" : "." + fraction)
  }

  /// Fixed decimals: num(1234.5, 1) → "1 234.5"; nil → "—".
  public static func num(_ n: Double?, _ decimals: Int = 0) -> String {
    guard let n, !n.isNaN else { return "—" }
    return fmt(n, min: decimals, max: decimals)
  }

  /// Weight with trailing zeros trimmed: 22.5 → "22.5", 20 → "20".
  public static func kg(_ n: Double?) -> String {
    guard let n else { return "—" }
    return fmt(jsRound(n * 100) / 100, min: 0, max: 2)
  }

  /// A saved value in full, the text a form's checks read while its field,
  /// shown rounded (`field`), is left alone (`ReadBack`; typed values are
  /// saved as typed, the user's rule; docs/audit-save-failures-plan.md
  /// step 3): 1.436 → "1.436", nil → "". Up to 10 decimals: a value worked
  /// back from a stored one (per 100 g to per dose) carries binary noise
  /// near the 16th digit, which is dropped; nobody types 11 decimals.
  public static func asSaved(_ n: Double?) -> String {
    guard let n, n.isFinite else { return "" }
    return fmt(n, min: 0, max: 10)
  }

  /// `asSaved` with a decimal comma and no group spaces ("22,555",
  /// "1200"): behind a set's row and a label line (`ReadBack`,
  /// `LabelReadBack`), which the readers there parse back exactly.
  public static func asSavedComma(_ n: Double) -> String {
    asSaved(n).replacingOccurrences(of: group, with: "").replacingOccurrences(of: ".", with: ",")
  }

  /// "9 cigarettes + 8 vape sessions", "1 pouch": the product's name in
  /// front when it isn't the unit itself; a plain one-word name lower-cased.
  public struct UnitCount: Sendable {
    public let name: String?
    public let unit: String
    public let count: Double
    public init(name: String? = nil, unit: String, count: Double) {
      self.name = name
      self.unit = unit
      self.count = count
    }

    /// Adds `c` to the row with its name and unit, or as a new row last.
    static func add(_ c: UnitCount, to rows: inout [UnitCount]) {
      if let i = rows.firstIndex(where: { $0.name == c.name && $0.unit == c.unit }) {
        rows[i] = UnitCount(name: c.name, unit: c.unit, count: rows[i].count + c.count)
      } else {
        rows.append(c)
      }
    }

    /// Several days' rows as one, the most first, ties in the order first
    /// logged (as `Exposures.countsByUnit`; Last week review's Nicotine).
    public static func merged(_ days: [[UnitCount]]) -> [UnitCount] {
      var rows: [UnitCount] = []
      for d in days { for c in d { add(c, to: &rows) } }
      return rows.enumerated().sorted { a, b in a.1.count != b.1.count ? a.1.count > b.1.count : a.0 < b.0 }.map(\.1)
    }
  }

  /// A name that ends with its unit ("Nicotine pouch") is shown as typed
  /// with the plural on its end, never "Nicotine pouch pouch" (answer 1a,
  /// docs/ui-critique-plan.md, 2026-11-27).
  public static func unitCounts(_ byUnit: [UnitCount]) -> String {
    byUnit.map { u in
      let plural = { (w: String) in
        u.count == 1 ? w : w.contains(/(s|sh|ch|x)$/) ? "\(w)es" : "\(w)s"
      }
      let n = (u.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      if n.isEmpty || n.lowercased() == u.unit.lowercased() { return "\(kg(u.count)) \(plural(u.unit))" }
      if !u.unit.isEmpty, n.lowercased().hasSuffix(u.unit.lowercased()) { return "\(kg(u.count)) \(plural(n))" }
      let prefix = n.wholeMatch(of: /[A-Z][a-z]+/) != nil ? n.lowercased() : n
      return "\(kg(u.count)) \(prefix) \(plural(u.unit))"
    }.joined(separator: " + ")
  }

  /// "1 drink", "2 drinks", "1.3 drinks" (a decimal only when not whole).
  public static func drinksText(_ n: Double) -> String {
    let r = jsRound(n * 10) / 10
    let whole = r == r.rounded(.towardZero)
    return "\(whole ? num(r, 0) : num(r, 1)) drink\(r == 1 ? "" : "s")"
  }

  /// Rounded whole number with thousands separator (kcal).
  public static func metric(_ n: Double?) -> String {
    num(n.map(jsRound), 0)
  }

  /// Signed percent: "+12 %", "−3 %".
  public static func pct(_ n: Double?) -> String {
    guard let n else { return "—" }
    let r = jsRound(n)
    let sign = r > 0 ? "+" : r < 0 ? "−" : ""
    return "\(sign)\(Int(abs(r)))\u{a0}%"
  }

  /// Signed decimal: signed(-0.42, 1) → "−0.4", signed(0, 1) → "±0.0".
  public static func signed(_ n: Double, _ decimals: Int = 1) -> String {
    let f = pow(10, Double(decimals))
    let r = jsRound(n * f) / f
    if r == 0 { return "±\(num(0, decimals))" }
    return "\(r > 0 ? "+" : "−")\(num(abs(r), decimals))"
  }

  private static func parts(_ d: Date) -> DateComponents {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = FoodDay.timeZone
    return c.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
  }

  private static let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

  /// "Sat 18.10." (year added when not the current year).
  public static func shortDate(_ d: Date, now: Date = Date()) -> String {
    let p = parts(d)
    let year = p.year == parts(now).year ? "" : String(p.year!)
    return "\(weekdays[p.weekday! - 1]) \(p.day!).\(p.month!).\(year)"
  }

  /// "07:30".
  public static func clock(_ d: Date) -> String {
    let p = parts(d)
    return String(format: "%02d:%02d", p.hour!, p.minute!)
  }

  /// "Sat 18.10. 07:30".
  public static func dateTime(_ d: Date, now: Date = Date()) -> String {
    "\(shortDate(d, now: now)) \(clock(d))"
  }

  /// A day key "YYYY-MM-DD" → "Sat 18.10." (no time-zone shift).
  public static func dayLabel(_ day: String, now: Date = Date()) -> String {
    guard let d = Timestamp.parse("\(day)T12:00:00Z") else { return day }
    return shortDate(d, now: now)
  }

  /// Day key → "18.10." (chart ticks).
  public static func dayMonth(_ day: String) -> String {
    let p = day.split(separator: "-").map { Int($0) ?? 0 }
    guard p.count == 3 else { return day }
    return "\(p[2]).\(p[1])."
  }

  /// Minutes since local midnight → "07:30" (25:00 → "01:00").
  public static func minutesClock(_ min: Double) -> String {
    let m = (jsRound(min).truncatingRemainder(dividingBy: 1440) + 1440).truncatingRemainder(dividingBy: 1440)
    return String(format: "%02d:%02d", Int((m / 60).rounded(.down)), Int(m.truncatingRemainder(dividingBy: 60)))
  }

  /// A supplement's dose line: "25 µg", "2 doses, 50 µg", "1 dose".
  public static func doseText(dose: Double, strength: Double?, strengthUnit: String?) -> String {
    let doses = dose == 1 ? nil : "\(kg(dose)) doses"
    var amount: String?
    if let strength, let unit = strengthUnit, !unit.isEmpty { amount = "\(kg(strength * dose)) \(unit)" }
    let line = [doses, amount].compactMap { $0 }.joined(separator: ", ")
    return line.isEmpty ? "1 dose" : line
  }

  /// Minutes to the nearest half hour: 378 → "6.5 h", at least "0.5 h".
  public static func halfHours(_ min: Double) -> String {
    let h = max(0.5, jsRound(min / 30) / 2)
    return "\(h == h.rounded(.towardZero) ? num(h, 0) : num(h, 1)) h"
  }

  /// Minutes → "11 h 30 min" / "45 min".
  public static func hoursMinutes(_ min: Double) -> String {
    let m = jsRound(min)
    let h = Int((m / 60).rounded(.down))
    let r = Int(m.truncatingRemainder(dividingBy: 60))
    if h == 0 { return "\(r)\u{a0}min" }
    return r == 0 ? "\(h)\u{a0}h" : "\(h)\u{a0}h \(r)\u{a0}min"
  }

  /// Seconds → "7 h 32 min" (the phone's readouts; not in the fixtures).
  public static func duration(seconds: Int) -> String {
    let m = (seconds + 30) / 60
    return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
  }

  /// Nutrient amounts of any size: 1 234 · 12.3 · 1.23 · 0.0245.
  public static func amount(_ n: Double?) -> String {
    guard let v = n, !v.isNaN else { return "—" }
    if v == 0 { return "0" }
    if abs(v) >= 100 { return num(v, 0) }
    if abs(v) >= 1 { return fmt(jsRound(v * 10) / 10, min: 0, max: 1) }
    return (v.sign == .minus ? "−" : "") + DecimalDigits(abs(v)).significant(3)
  }

  /// Below this a day's caffeine reads "None".
  public static let caffeineNoneBelowMg = 10.0

  /// Substances → Caffeine's line: the day's (or night's) total and when
  /// it's mostly cleared. `noneWithClear`: the fixtures' "None today, mostly
  /// cleared by 06:10" for last night's caffeine; Specimen says just "None
  /// today" (your rule, 2026-11-11).
  public static func caffeineLine(mg: Double, clearAt: Date?, now: Date, tonight: Bool, noneWithClear: Bool = true) -> String {
    let later = clearAt.map { $0 > now ? ", mostly cleared by \(clock($0))" : "" } ?? ""
    if mg < caffeineNoneBelowMg { return "None \(tonight ? "tonight" : "today")\(noneWithClear ? later : "")" }
    return "\(tonight ? "Tonight" : "Today") \(metric(mg)) mg\(clearAt == nil ? "" : later.isEmpty ? ", mostly cleared" : later)"
  }
}

/// Postgres timestamps as PostgREST sends them ("2026-11-08T10:00:00.123456+00:00").
public enum Timestamp {
  public static func parse(_ s: String) -> Date? {
    let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    let plain = Date.ISO8601FormatStyle()
    // ISO8601FormatStyle takes at most milliseconds; cut longer fractions.
    var t = s
    if let dot = t.firstIndex(of: "."), let end = t[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
      let digits = t[t.index(after: dot)..<end]
      if digits.count > 3 { t.replaceSubrange(t.index(dot, offsetBy: 4)..<end, with: "") }
    }
    return (try? withFraction.parse(t)) ?? (try? plain.parse(t))
  }

  /// "2026-11-08T10:00:00Z" for SQL bounds.
  public static func iso(_ d: Date) -> String {
    d.formatted(Date.ISO8601FormatStyle())
  }
}
