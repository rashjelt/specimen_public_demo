// Blood pressure on Body (batch C, 2026-11-11): the limits a typed reading
// must meet (the server's checks, so a refusal shows before it's queued),
// the morning and evening a reading belongs to, and the averages over
// 30 days, 90 days and a year. Home readings come in series (a week of
// mornings and evenings every few months, Sharman 2016), not every day,
// so the averages span weeks, not days. Values are kept as typed; the
// averages are derived on read.
import Foundation

public enum BloodPressure {
  /// One reading as the averages need it.
  public struct Reading: Sendable, Equatable {
    public let measuredAt: Date
    public let systolic: Int
    public let diastolic: Int
    public let pulse: Int?

    public init(measuredAt: Date, systolic: Int, diastolic: Int, pulse: Int?) {
      self.measuredAt = measuredAt
      self.systolic = systolic
      self.diastolic = diastolic
      self.pulse = pulse
    }
  }

  public static let systolicRange = 50...300
  public static let diastolicRange = 30...200
  public static let pulseRange = 20...250
  public static let noteMax = 200

  /// A checked reading, or the first thing wrong with it in words.
  public struct Typed: Sendable, Equatable {
    public let systolic: Int
    public let diastolic: Int
    public let pulse: Int?
    public let note: String?
  }

  /// Reads the form's text: whole numbers only, inside the limits, systolic
  /// above diastolic. A decimal or a value outside them is refused, never
  /// rounded or clamped. An empty pulse or note is none.
  public static func parse(systolic: String, diastolic: String, pulse: String, note: String) -> Result<Typed, Refusal> {
    do {
      let sys = try whole(systolic, "Systolic", systolicRange, "mmHg")
      let dia = try whole(diastolic, "Diastolic", diastolicRange, "mmHg")
      let p = pulse.trimmingCharacters(in: .whitespaces).isEmpty ? nil : try whole(pulse, "Pulse", pulseRange, "bpm")
      return .success(try check(systolic: sys, diastolic: dia, pulse: p, note: note))
    } catch let r as Refusal {
      return .failure(r)
    } catch {
      return .failure(Refusal(message: "\(error)"))
    }
  }

  /// The same checks on numbers (the phone's write checks them again).
  public static func check(systolic: Int, diastolic: Int, pulse: Int?, note: String?) throws -> Typed {
    guard systolicRange.contains(systolic) else { throw Refusal(message: "Systolic must be 50–300 mmHg") }
    guard diastolicRange.contains(diastolic) else { throw Refusal(message: "Diastolic must be 30–200 mmHg") }
    if let pulse, !pulseRange.contains(pulse) { throw Refusal(message: "Pulse must be 20–250 bpm") }
    guard systolic > diastolic else { throw Refusal(message: "Systolic must be higher than diastolic") }
    let n = cleanNote(note)
    if let n, n.count > noteMax { throw Refusal(message: "Note: at most \(noteMax) characters") }
    return Typed(systolic: systolic, diastolic: diastolic, pulse: pulse, note: n)
  }

  /// Trimmed; empty is none.
  public static func cleanNote(_ note: String?) -> String? {
    guard let t = note?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
    return t
  }

  public struct Refusal: Error, Sendable, Equatable, CustomStringConvertible {
    public let message: String
    public var description: String { message }
  }

  private static func whole(_ text: String, _ what: String, _ range: ClosedRange<Int>, _ unit: String) throws -> Int {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard !t.isEmpty else { throw Refusal(message: "\(what) is missing") }
    guard t.allSatisfy(\.isASCIIDigit), let n = Int(t) else {
      if t.contains(",") || t.contains(".") { throw Refusal(message: "\(what) must be a whole number") }
      throw Refusal(message: "\(what) must be \(range.lowerBound)–\(range.upperBound) \(unit)")
    }
    guard range.contains(n) else { throw Refusal(message: "\(what) must be \(range.lowerBound)–\(range.upperBound) \(unit)") }
    return n
  }

  // MARK: - Morning and evening

  /// The two times of day the home protocol measures at: morning (04:00 to
  /// noon, before food and medication) and evening (17:00 to 04:00).
  /// Readings between noon and 17:00 are neither; they count only in "All".
  public enum Period: String, Sendable, CaseIterable {
    case morning = "Morning", evening = "Evening"
  }

  /// Local hours, from inclusive, until exclusive; evening runs past midnight.
  public static let morningHours = (from: 4, until: 12)  // science: decisions.md 2026-12-07
  public static let eveningHours = (from: 17, until: 4)  // science: decisions.md 2026-12-07

  public static func period(_ at: Date, timeZone: TimeZone = FoodDay.timeZone) -> Period? {
    let h = FoodDay.localHour(at, timeZone: timeZone)
    if h >= morningHours.from && h < morningHours.until { return .morning }
    if h >= eveningHours.from || h < eveningHours.until { return .evening }
    return nil
  }

  // MARK: - Averages

  /// The mean of some readings (unrounded; the screen rounds to whole mmHg).
  public struct Average: Sendable, Equatable {
    public let systolic: Double
    public let diastolic: Double
    /// Over the readings that have a pulse; nil when none has.
    public let pulse: Double?
    public let count: Int
  }

  public static func average(_ readings: [Reading]) -> Average? {
    guard !readings.isEmpty else { return nil }
    let n = Double(readings.count)
    let pulses = readings.compactMap(\.pulse)
    return Average(
      systolic: Double(readings.reduce(0) { $0 + $1.systolic }) / n,
      diastolic: Double(readings.reduce(0) { $0 + $1.diastolic }) / n,
      pulse: pulses.isEmpty ? nil : Double(pulses.reduce(0, +)) / Double(pulses.count),
      count: readings.count)
  }

  /// One window's averages: every reading, and the morning and evening ones.
  public struct Window: Sendable, Equatable {
    public let days: Int
    public let all: Average
    public let morning: Average?
    public let evening: Average?
  }

  /// The windows the summary shows.
  public static let windowDays = [30, 90, 365]

  /// Averages over the last 30 days, 90 days and year up to `now`. A wider
  /// window holding no more readings than the narrower one is left out, so
  /// the same numbers never show twice.
  public static func windows(_ readings: [Reading], now: Date, timeZone: TimeZone = FoodDay.timeZone) -> [Window] {
    var out: [Window] = []
    var lastCount = 0
    for days in windowDays {
      let from = now.addingTimeInterval(-Double(days) * 86_400)
      // `!(now < t)`, not `t <= now`: see FastTime.notAfter.
      let inside = readings.filter { $0.measuredAt > from && FastTime.notAfter($0.measuredAt, now) }
      guard inside.count > lastCount, let all = average(inside) else { continue }
      lastCount = inside.count
      out.append(
        Window(
          days: days, all: all,
          morning: average(inside.filter { period($0.measuredAt, timeZone: timeZone) == .morning }),
          evening: average(inside.filter { period($0.measuredAt, timeZone: timeZone) == .evening })))
    }
    return out
  }

  /// "Last 30 days", "Last 90 days", "Last year".
  public static func windowLabel(_ days: Int) -> String {
    days == 365 ? "Last year" : "Last \(days) days"
  }

  /// "128/82" (whole mmHg, as monitors show them).
  public static func pair(_ systolic: Double, _ diastolic: Double) -> String {
    "\(Format.num(systolic, 0))/\(Format.num(diastolic, 0))"
  }
}

extension Character {
  fileprivate var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
