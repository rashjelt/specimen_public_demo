// Calendar days in the app's time zone (dayKey, addDays, foodDayKey). Day
// keys are
// "yyyy-MM-dd" strings, the same as Postgres `date` values.
import Foundation

public enum FoodDay {
  /// The one place timestamps become calendar days.
  public static let timeZone = TimeZone(identifier: "Europe/Helsinki")!

  /// The food day starts at 04:00 local time (FOOD_DAY_ROLLOVER_HOURS), as
  /// Oura's activity day does (`OuraMap`'s half hours count from it).
  public static let rolloverHours = 4  // science: decisions.md 2026-12-07

  static let utc = TimeZone(identifier: "UTC")!
  /// Built once: a readout asks for thousands of days, and building a
  /// calendar each time was most of their cost (2026-11-12).
  private static let localCalendar = makeCalendar(timeZone)
  static let utcCalendar = makeCalendar(utc)

  private static func makeCalendar(_ timeZone: TimeZone) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = timeZone
    return c
  }

  private static func calendar(_ timeZone: TimeZone) -> Calendar {
    timeZone == Self.timeZone ? localCalendar : timeZone == utc ? utcCalendar : makeCalendar(timeZone)
  }

  /// The calendar day of an instant in `timeZone`, as "yyyy-MM-dd".
  public static func dayKey(_ instant: Date, timeZone: TimeZone = timeZone) -> String {
    let d = calendar(timeZone).dateComponents([.year, .month, .day], from: instant)
    return key(d.year!, d.month!, d.day!)
  }

  /// "%04d-%02d-%02d" without String(format:), which is slow.
  static func key(_ y: Int, _ m: Int, _ d: Int) -> String {
    guard y >= 0, m >= 0, d >= 0 else { return String(format: "%04d-%02d-%02d", y, m, d) }
    func pad(_ n: Int, _ width: Int) -> String {
      let s = String(n)
      return s.count >= width ? s : String(repeating: "0", count: width - s.count) + s
    }
    return "\(pad(y, 4))-\(pad(m, 2))-\(pad(d, 2))"
  }

  /// The local hour (0–23) of an instant in `timeZone`.
  public static func localHour(_ instant: Date, timeZone: TimeZone = timeZone) -> Int {
    calendar(timeZone).component(.hour, from: instant)
  }

  /// Local clock minutes since midnight (0–1439) of an instant; nil when
  /// the time can't be read.
  public static func localMinutes(_ iso: String, timeZone: TimeZone = timeZone) -> Double? {
    guard let d = Timestamp.parse(iso) else { return nil }
    let c = calendar(timeZone).dateComponents([.hour, .minute], from: d)
    return Double(c.hour! * 60 + c.minute!)
  }

  /// A day key as whole days since 1970-01-01 (UTC calendar arithmetic, so
  /// clock changes don't count); nil when it isn't a day key.
  public static func dayNumber(_ day: String) -> Int? {
    let p = day.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3, let d = utcCalendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
    return Int((d.timeIntervalSince1970 / 86_400).rounded())
  }

  /// "2026-03-31" + 1 → "2026-04-01". Pure date arithmetic, no time zone.
  public static func addDays(_ day: String, _ n: Int) -> String {
    let parts = day.split(separator: "-").compactMap { Int($0) }
    precondition(parts.count == 3, "not a day key: \(day)")
    let cal = utcCalendar
    let start = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
    return dayKey(cal.date(byAdding: .day, value: n, to: start)!, timeZone: utc)
  }

  /// The instant a food day starts: 04:00 local time on that date. It
  /// ends where the next one starts.
  public static func start(of day: String, timeZone: TimeZone = timeZone, rolloverHours: Int = rolloverHours) -> Date {
    dateFromMs(zonedToUtcMs(day, rolloverHours, 0, timeZone: timeZone))
  }

  /// The food day's start (ms), through `zonedToUtcMs` as every caller
  /// before it, so a time zone's clock change resolves as it always has.
  public static func startMs(_ day: String, timeZone: TimeZone = timeZone) -> Double {
    zonedToUtcMs(day, rolloverHours, 0, timeZone: timeZone)
  }

  /// The latest meal time on `day` (ms): the last half hour before the
  /// next day starts (03:30), as the meal times step in half hours. On the
  /// spring change night 03:30 doesn't exist and moves forward (04:30).
  public static func lastMealMs(_ day: String) -> Double {
    let m = rolloverHours * 60 - 30
    return zonedToUtcMs(addDays(day, 1), m / 60, m % 60)
  }

  /// The food day an instant belongs to: before 04:00 local time it is
  /// still the previous day. During a
  /// night out the day runs on past 04:00 (Substances' night windows).
  public static func foodDayKey(
    _ instant: Date, timeZone: TimeZone = timeZone, rolloverHours: Int = rolloverHours
  ) -> String {
    let day = dayKey(instant, timeZone: timeZone)
    return localHour(instant, timeZone: timeZone) < rolloverHours ? addDays(day, -1) : day
  }

  /// Wall-clock minutes from local midnight at the start of the food day
  /// `day` to the instant: whole days between × 1440 + local h × 60 + m.
  /// 18:00 → 1080; 01:00 the next night → 1500; 05:00 the next morning →
  /// 1740, which a night out's food day can hold (the clock-only
  /// `foodDayMinutes(_:)` reads it as 300, the day's first meal).
  public static func foodDayMinutes(_ iso: String, day: String, timeZone: TimeZone = timeZone) -> Double? {
    guard let d = Timestamp.parse(iso) else { return nil }
    let c = calendar(timeZone).dateComponents([.year, .month, .day, .hour, .minute], from: d)
    let days = WeightTrend.daysBetween(day, key(c.year!, c.month!, c.day!))
    return Double(days * 1440 + c.hour! * 60 + c.minute!)
  }
}

// MARK: - Calendar

extension FoodDay {
  static let halfHourMs = 30 * 60_000.0

  /// Local wall time → UTC ms, worked out
  /// (two offset passes): a skipped spring time moves forward, a repeated
  /// autumn time is its second pass.
  public static func zonedToUtcMs(_ day: String, _ hh: Int, _ mm: Int, timeZone: TimeZone = timeZone) -> Double {
    let p = day.split(separator: "-").compactMap { Int($0) }
    precondition(p.count == 3, "not a day key: \(day)")
    let wall = epochMs(utcCalendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: hh, minute: mm))!)
    func offset(_ t: Double) -> Double { Double(timeZone.secondsFromGMT(for: dateFromMs(t))) * 1000 }
    let t = wall - offset(wall)
    return wall - offset(t)
  }

  /// Minutes since local midnight on the food day, by the clock alone:
  /// 07:30 → 450; 01:00 the next night → 1500. For "now" and Oura's
  /// times; a meal on a known food day uses `foodDayMinutes(_:day:)`.
  public static func foodDayMinutes(_ iso: String, timeZone: TimeZone = timeZone) -> Double? {
    guard let d = Timestamp.parse(iso) else { return nil }
    var c = Calendar(identifier: .gregorian)
    c.timeZone = timeZone
    let h = c.component(.hour, from: d)
    let m = c.component(.minute, from: d)
    let min = Double(h * 60 + m)
    return h < rolloverHours ? min + 1440 : min
  }

  /// The nearest 30 minutes, ties up.
  public static func roundToHalfHour(ms: Double) -> Double { jsRound(ms / halfHourMs) * halfHourMs }

  /// A meal logged for today: the next :00 or :30, never past the food
  /// day's 03:30 (unless a night out runs the day on).
  public static func defaultMealTime(nowMs t: Double, openEnd: Bool = false) -> Double {
    let next = ((t + halfHourMs) / halfHourMs).rounded(.down) * halfHourMs
    return openEnd || foodDayKey(dateFromMs(next)) == foodDayKey(dateFromMs(t)) ? next : next - halfHourMs
  }

  /// A meal time moved by `deltaMin`, kept within the food day (04:00 to
  /// 03:30 the next night; no later limit during a night out).
  public static func shiftMealTime(ms: Double, deltaMin: Double, foodDay: String, openEnd: Bool = false) -> Double {
    let first = startMs(foodDay)
    let last = openEnd ? Double.infinity : lastMealMs(foodDay)
    return min(last, max(first, ms + deltaMin * 60_000))
  }

  /// A night out's day may run 12 h past the next 04:00.
  public static let nightGraceMs = 12 * 3_600_000.0  // science: decisions.md 2026-12-06

  /// Whether a corrected meal time can belong to `day`.
  public static func inMealDay(_ day: String, _ iso: String) -> Bool {
    guard let t = parseMs(iso) else { return false }
    let from = startMs(day)
    let to = startMs(addDays(day, 1)) + nightGraceMs
    return t >= from && t < to
  }

  /// ISO 8601 week number.
  public static func isoWeek(_ day: String) -> Int {
    let thursday = addDays(weekStart(day), 3)
    let days = WeightTrend.daysBetween("\(thursday.prefix(4))-01-01", thursday)
    return days / 7 + 1
  }

  public static func monthStart(_ day: String) -> String { "\(day.prefix(7))-01" }

  /// Same day-of-month n months later, clamped (31.1. + 1 → 28./29.2.).
  public static func addMonths(_ day: String, _ n: Int) -> String {
    let p = day.split(separator: "-").compactMap { Int($0) }
    let total = p[0] * 12 + (p[1] - 1) + n
    let yy = Int((Double(total) / 12).rounded(.down))
    let mm = total - yy * 12 + 1
    let last = daysInMonth(year: yy, month: mm)
    return String(format: "%04d-%02d-%02d", yy, mm, min(p[2], last))
  }

  public static func monthEnd(_ day: String) -> String { addDays(monthStart(addMonths(monthStart(day), 1)), -1) }

  static func daysInMonth(year: Int, month: Int) -> Int {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    let d = c.date(from: DateComponents(year: year, month: month, day: 1))!
    return c.range(of: .day, in: .month, for: d)!.count
  }

  /// "November 2026".
  public static func monthName(_ day: String) -> String {
    let months = [
      "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November",
      "December",
    ]
    return "\(months[(Int(day.dropFirst(5).prefix(2)) ?? 1) - 1]) \(day.prefix(4))"
  }
}
