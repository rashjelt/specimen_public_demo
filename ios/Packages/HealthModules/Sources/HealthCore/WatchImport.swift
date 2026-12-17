// What Specimen saves from the Apple Watch (docs/apple-health-plan.md step 3):
// workouts the Watch recorded into `workouts` and `runs`, and its VO2 max,
// breathing rate and wrist temperature into `watch_readings`, each row keyed
// by its Apple Health id. Saved for later (the Run tab); nothing counts them.
// Pure logic: the AppleHealth target reads HealthKit into the samples below.
import Foundation

/// A workout as Apple Health has it, with its statistics.
public struct WatchWorkoutSample: Sendable, Equatable {
  /// The HKWorkout's UUID.
  public let id: String
  /// The activity's name ("Traditional Strength Training").
  public let activity: String
  public let start: Date
  public let end: Date
  public let durationS: Double
  public let distanceM: Double?
  public let activeKcal: Double?
  public let avgHr: Double?
  public let maxHr: Double?
  /// HKDevice.model ("Watch") and .hardwareVersion ("Watch7,1").
  public let model: String?
  public let hardware: String?

  public init(
    id: String, activity: String, start: Date, end: Date, durationS: Double, distanceM: Double?, activeKcal: Double?,
    avgHr: Double?, maxHr: Double?, model: String?, hardware: String?
  ) {
    self.id = id
    self.activity = activity
    self.start = start
    self.end = end
    self.durationS = durationS
    self.distanceM = distanceM
    self.activeKcal = activeKcal
    self.avgHr = avgHr
    self.maxHr = maxHr
    self.model = model
    self.hardware = hardware
  }
}

public enum WatchReadingKind: String, Sendable, CaseIterable {
  case vo2Max = "vo2_max"
  case breathingRate = "breathing_rate"
  case wristTemperature = "wrist_temperature"
}

/// One reading as Apple Health has it, in Specimen's unit (ml/kg/min,
/// breaths/min, °C).
public struct WatchReadingSample: Sendable, Equatable {
  public let id: String
  public let kind: WatchReadingKind
  public let start: Date
  public let end: Date
  public let value: Double
  public let model: String?
  public let hardware: String?

  public init(
    id: String, kind: WatchReadingKind, start: Date, end: Date, value: Double, model: String?, hardware: String?
  ) {
    self.id = id
    self.kind = kind
    self.start = start
    self.end = end
    self.value = value
    self.model = model
    self.hardware = hardware
  }
}

/// A `workouts` or `runs` row (source apple_health).
public struct WatchWorkoutRow: Sendable, Equatable {
  public enum Table: String, Sendable { case workouts, runs }
  public let table: Table
  public let id: String
  /// strength, walking, cycling, hiit, running or other.
  public let kind: String
  public let activity: String
  public let startedAt: String
  public let endedAt: String
  public let durationS: Int
  public let distanceM: Int?
  public let activeKcal: Int?
  public let avgHr: Int?
  public let maxHr: Int?
}

/// A `watch_readings` row.
public struct WatchReadingRow: Sendable, Equatable {
  public let id: String
  public let kind: WatchReadingKind
  public let measuredAt: String
  public let endedAt: String?
  public let value: Double
  public let device: String?
}

public enum WatchImport {
  /// How far back the first import reaches.
  public static let firstDays = 180

  /// Recorded by an Apple Watch: its device's model starts with "Watch".
  /// Oura and the iPhone write workouts and readings to Apple Health too.
  public static func isWatch(model: String?) -> Bool { model?.hasPrefix("Watch") ?? false }

  /// A workout's name → its kind.
  public static func classify(_ name: String) -> String {
    let n = name.lowercased().replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
    func has(_ pattern: String) -> Bool { n.range(of: pattern, options: .regularExpression) != nil }
    if has(#"\brun|jog|treadmill"#) { return "running" }
    if has("strength|weight|lifting|functional|crossfit|core training|gym|resistance") { return "strength" }
    if has("high intensity|hiit|interval") { return "hiit" }
    if has("walk|hik") { return "walking" }
    if has("cycl|bik|spinning") { return "cycling" }
    return "other"
  }

  /// The ingest API's limits: a heart rate outside 30–230
  /// or kcal outside 0–10 000 is left empty, not changed.
  static func hr(_ v: Double?) -> Int? { v.flatMap { $0 >= 30 && $0 <= 230 ? Int(jsRound($0)) : nil } }
  static func kcal(_ v: Double?) -> Int? { v.flatMap { $0 >= 0 && $0 <= 10_000 ? Int(jsRound($0)) : nil } }

  /// A Watch workout's row; nil for one another device recorded, or one
  /// under a minute or over a day (the ingest API's rule). A run with a
  /// distance of 100 m–100 km goes to `runs`, as the ingest API does.
  public static func row(_ w: WatchWorkoutSample) -> WatchWorkoutRow? {
    guard isWatch(model: w.model), w.durationS >= 60, w.durationS <= 86_400 else { return nil }
    let kind = classify(w.activity)
    let distance = w.distanceM.flatMap { $0 >= 0 ? Int(jsRound($0)) : nil }
    let isRun = kind == "running" && (w.distanceM.map { $0 >= 100 && $0 <= 100_000 } ?? false)
    return WatchWorkoutRow(
      table: isRun ? .runs : .workouts, id: w.id.lowercased(), kind: kind, activity: w.activity,
      startedAt: isoString(ms: epochMs(w.start)), endedAt: isoString(ms: epochMs(w.end)), durationS: Int(jsRound(w.durationS)),
      distanceM: distance, activeKcal: kcal(w.activeKcal), avgHr: hr(w.avgHr), maxHr: hr(w.maxHr))
  }

  /// A Watch reading's row; nil for another device's or a value of 0 or less.
  public static func row(_ r: WatchReadingSample) -> WatchReadingRow? {
    guard isWatch(model: r.model), r.value > 0, r.value.isFinite else { return nil }
    let start = isoString(ms: epochMs(r.start))
    let end = isoString(ms: epochMs(r.end))
    return WatchReadingRow(
      id: r.id.lowercased(), kind: r.kind, measuredAt: start, endedAt: end == start ? nil : end, value: r.value,
      device: r.hardware)
  }

  /// The Watch's name for Settings ("Apple Watch Series 9") from its
  /// hardware model; one not in the table shows its model in parentheses.
  public static func name(hardware: String?) -> String {
    guard let hardware else { return "Apple Watch" }
    let parts = hardware.dropFirst("Watch".count).split(separator: ",").compactMap { Int($0) }
    guard hardware.hasPrefix("Watch"), parts.count == 2 else { return "Apple Watch (\(hardware))" }
    let (major, minor) = (parts[0], parts[1])
    let model: String? =
      switch (major, minor) {
      case (3, 1...4): "Series 3"
      case (4, 1...4): "Series 4"
      case (5, 1...4): "Series 5"
      case (5, 9...12): "SE"
      case (6, 1...4): "Series 6"
      case (6, 6...9): "Series 7"
      case (6, 10...13): "SE (2nd generation)"
      case (6, 14...17): "Series 8"
      case (6, 18): "Ultra"
      case (7, 1...4): "Series 9"
      case (7, 5): "Ultra 2"
      case (7, 8...11): "Series 10"
      default: nil
      }
    return model.map { "Apple Watch \($0)" } ?? "Apple Watch (\(hardware))"
  }
}
