// Oura's records turned into the app's rows (oura_daily, runs, workouts):
// a port of lib/oura/map.ts and of syncOura's windows and row matching
// (OuraSync.swift) in lib/oura/client.ts, which go when the phone fetches from Oura itself
// (local-first plan step 5). Rows are columns by name, as the server's
// tables have them. Checked against ios/Fixtures/oura-map.json, made by
// that TypeScript (OuraMapTests).
import Foundation

/// A JSON value as Oura sends it or a row's column holds it (objects unordered, like jsonb).
public indirect enum OuraJSON: Sendable, Equatable, Decodable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([OuraJSON])
  case object([String: OuraJSON])

  public init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if c.decodeNil() {
      self = .null
    } else if let b = try? c.decode(Bool.self) {
      self = .bool(b)
    } else if let x = try? c.decode(Double.self) {
      self = .number(x)
    } else if let s = try? c.decode(String.self) {
      self = .string(s)
    } else if let a = try? c.decode([OuraJSON].self) {
      self = .array(a)
    } else {
      self = .object(try c.decode([String: OuraJSON].self))
    }
  }

  /// map.ts's `n`: a finite number, else nil.
  public var number: Double? {
    if case .number(let x) = self, x.isFinite { return x }
    return nil
  }

  /// map.ts's `s`: a string, else nil.
  public var string: String? {
    if case .string(let s) = self { return s }
    return nil
  }

  static func of(_ x: Double?) -> OuraJSON { x.map(OuraJSON.number) ?? .null }
  static func of(_ s: String?) -> OuraJSON { s.map(OuraJSON.string) ?? .null }
}

/// One Oura record, or one row's columns.
public typealias OuraRecord = [String: OuraJSON]

public enum OuraMap {
  /// Days back a sync fetches (plus tomorrow).
  public static let syncDays = 3
  /// The first sync's days back, for the evening activity estimate (Food →
  /// Suggest a meal): 60 evenings to check, each with up to 60 days before it.
  public static let firstSyncDays = EveningActivity.backtestDays + EveningActivity.windowDays
  /// Half hours in an activity day (04:00–04:00 local, `FoodDay.rolloverHours`).
  public static let halfHours = 48
  /// What counts as flat: at least 15 minutes at the same value, from 3 MET
  /// (no real movement stays that still).
  public static let flat = (minMinutes: 15.0, minMet: 3.0)  // science: decisions.md 2026-12-06
  /// Without a class for the minute, from 1.5 MET counts as activity: Oura's
  /// own lowest active line, and Tremblay 2017's sedentary edge (≤ 1.5 MET).
  /// Days already synced keep the split they were stored with.
  public static let activeMetWithoutClass = 1.5  // science: decisions.md 2026-12-06

  // MARK: The requests

  public struct Request: Equatable, Sendable {
    public let path: String
    public let startDate: String
    public let endDate: String
  }

  /// syncOura's reads: `days` back to tomorrow (a sleep belongs to the day
  /// you wake up, and whether end_date is inclusive isn't documented);
  /// sleep from the day before, since Oura matches a sleep on the day it began.
  public static func requests(today: String, days: Int) -> [Request] {
    let start = FoodDay.addDays(today, -days)
    let end = FoodDay.addDays(today, 1)
    return ["daily_sleep", "daily_readiness", "daily_activity"].map { Request(path: $0, startDate: start, endDate: end) }
      + [Request(path: "sleep", startDate: FoodDay.addDays(start, -1), endDate: end),
         Request(path: "workout", startDate: start, endDate: end)]
  }

  // MARK: Days

  /// The columns of an Oura day the screens show (`raw` and `day` aside).
  public static let dayFields = [
    "sleep_score", "readiness_score", "activity_score", "steps", "active_kcal", "total_kcal", "hrv_avg",
    "lowest_hr", "avg_hr", "total_sleep_s", "deep_s", "rem_s", "light_s", "time_in_bed_s", "efficiency",
    "latency_s", "bedtime_start", "bedtime_end", "temp_deviation", "non_wear_s", "class_5_min",
  ]

  /// The night's main sleep period: `long_sleep` preferred, else any real
  /// sleep (not deleted or rest); the longest wins (naps are shorter).
  public static func mainSleep(_ periods: [OuraRecord]) -> OuraRecord? {
    let real = periods.filter { $0["type"]?.string != "deleted" && $0["type"]?.string != "rest" }
    let long = real.filter { $0["type"]?.string == "long_sleep" }
    let pool = long.isEmpty ? real : long
    guard var best = pool.first else { return nil }
    for p in pool.dropFirst() where (p["total_sleep_duration"]?.number ?? 0) > (best["total_sleep_duration"]?.number ?? 0) {
      best = p
    }
    return best
  }

  /// One row per Oura day, sorted by day. Sleep periods of days before
  /// `from` (the window's first day) are dropped, so no row comes from
  /// them alone. A day whose periods are all deleted or rest still gets an
  /// empty row, as map.ts does.
  public static func mergeDays(
    dailySleep: [OuraRecord], readiness: [OuraRecord], activity: [OuraRecord], sleep: [OuraRecord], from: String?
  ) -> [OuraRecord] {
    var rows: [String: OuraRecord] = [:]
    var raws: [String: OuraRecord] = [:]
    func row(_ day: OuraJSON?) -> String? {
      guard let d = day?.string else { return nil }
      if rows[d] == nil {
        rows[d] = Dictionary(uniqueKeysWithValues: dayFields.map { ($0, OuraJSON.null) })
        raws[d] = [:]
      }
      return d
    }
    for x in dailySleep {
      guard let d = row(x["day"]) else { continue }
      rows[d]!["sleep_score"] = .of(x["score"]?.number)
      raws[d]!["daily_sleep"] = .object(x)
    }
    for x in readiness {
      guard let d = row(x["day"]) else { continue }
      rows[d]!["readiness_score"] = .of(x["score"]?.number)
      rows[d]!["temp_deviation"] = .of(x["temperature_deviation"]?.number)
      raws[d]!["daily_readiness"] = .object(x)
    }
    for x in activity {
      guard let d = row(x["day"]) else { continue }
      let set: [(String, String)] = [
        ("activity_score", "score"), ("steps", "steps"), ("active_kcal", "active_calories"),
        ("total_kcal", "total_calories"), ("non_wear_s", "non_wear_time"),
      ]
      for (column, key) in set { rows[d]![column] = .of(x[key]?.number) }
      rows[d]!["class_5_min"] = .of(x["class_5_min"]?.string)
      // The summary only; the minute series stays in the record.
      raws[d]!["daily_activity"] = .object(x.filter { ["day", "score", "steps", "active_calories", "total_calories"].contains($0.key) })
    }
    var byDay: [String: [OuraRecord]] = [:]
    for p in sleep {
      guard let d = p["day"]?.string, from.map({ d >= $0 }) ?? true else { continue }
      byDay[d, default: []].append(p)
    }
    for (day, periods) in byDay {
      let m = mainSleep(periods)
      guard let d = row(.string(day)), let m else { continue }
      let set: [(String, String)] = [
        ("hrv_avg", "average_hrv"), ("lowest_hr", "lowest_heart_rate"), ("avg_hr", "average_heart_rate"),
        ("total_sleep_s", "total_sleep_duration"), ("deep_s", "deep_sleep_duration"), ("rem_s", "rem_sleep_duration"),
        ("light_s", "light_sleep_duration"), ("time_in_bed_s", "time_in_bed"), ("efficiency", "efficiency"),
        ("latency_s", "latency"),
      ]
      for (column, key) in set { rows[d]![column] = .of(m[key]?.number) }
      rows[d]!["bedtime_start"] = .of(m["bedtime_start"]?.string)
      rows[d]!["bedtime_end"] = .of(m["bedtime_end"]?.string)
      // The summary, not the large 5-minute series.
      raws[d]!["sleep"] = .object(m.filter { !["heart_rate", "hrv", "movement_30_sec", "sleep_phase_5_min"].contains($0.key) })
    }
    return rows.keys.sorted().map { d in
      var r = rows[d]!
      r["day"] = .string(d)
      r["raw"] = .object(raws[d]!)
      return r
    }
  }

  // MARK: Half hours, wear time and flat stretches

  /// A stretch of minutes at one and the same MET: how an imported workout
  /// (the Apple Watch's, through Apple Health) looks in Oura's minute data.
  public struct FlatStretch: Equatable, Sendable {
    public let start: String
    public let end: String
    public let met: Double
  }

  /// MET-minutes above resting (MET − 1) per half hour from 04:00, split by
  /// Oura's 5-minute class (`rest`: rest and inactive, `active`: low to high);
  /// when the minute data ends (`through`); the flat stretches and `usual`,
  /// the median MET above resting of the other awake, worn minutes.
  public struct Activity: Equatable, Sendable {
    public var rest: [Double]
    public var active: [Double]
    public var through: String
    public var stretches: [FlatStretch]
    public var usual: Double
  }

  /// map.ts's activityHalfHours. Oura sends the day in progress as a full
  /// 24 h series with filler after the last real minute, so the data ends at
  /// the last minute with a MET value that Oura classed as worn (1–5), never
  /// after `nowMs` (the sync). Non-wear minutes count as nothing. Nil
  /// without minute data.
  public static func activityHalfHours(
    _ doc: OuraRecord, timeZone: TimeZone = FoodDay.timeZone, nowMs: Double = .infinity,
    activeMet: Double = activeMetWithoutClass
  ) -> Activity? {
    guard case .object(let met)? = doc["met"], case .array(let items)? = met["items"],
      let start = met["timestamp"]?.string, let t0Date = Timestamp.parse(start)
    else { return nil }
    let interval = met["interval"]?.number ?? 60
    guard interval > 0 else { return nil }
    let t0 = epochMs(t0Date)
    let classes = Array((doc["class_5_min"]?.string ?? "").utf16)
    let notWorn = UInt16(48)  // "0"
    func cls(_ sec: Double) -> UInt16? {
      let i = Int((sec / 300).rounded(.down))
      return i < classes.count ? classes[i] : nil
    }
    func item(_ i: Int) -> Double? { i < items.count ? items[i].number : nil }
    let lastMet = items.indices.last { (item($0) ?? 0) > 0 } ?? -1
    let lastWorn = classes.lastIndex { (49...53).contains($0) } ?? -1  // "1"..."5"
    let endSec = min(Double(lastMet + 1) * interval, classes.isEmpty ? .infinity : Double(lastWorn + 1) * 300)
    guard endSec > 0, let startMinutes = FoodDay.foodDayMinutes(start, timeZone: timeZone) else { return nil }
    // Slots run on from the day's start; only the last hour of a DST-change
    // night (asleep) can land one slot off the clock.
    let slot0 = Int(((startMinutes - Double(FoodDay.rolloverHours * 60)) / 30).rounded(.down))
    var rest = [Double](repeating: 0, count: halfHours)
    var active = [Double](repeating: 0, count: halfHours)
    var i = 0
    while Double(i) * interval < endSec {
      defer { i += 1 }
      guard let v = item(i), v > 0 else { continue }
      let sec = Double(i) * interval
      let c = cls(sec)
      if c == notWorn { continue }
      let slot = slot0 + Int((sec / 1800).rounded(.down))
      guard slot >= 0, slot < halfHours else { continue }
      let isActive = c.map { $0 >= 51 } ?? (v >= activeMet)  // class "3" and up
      let add = (max(0, v - 1) * interval) / 60
      if isActive { active[slot] += add } else { rest[slot] += add }
    }
    let r1 = { (x: Double) in jsRound(x * 10) / 10 }
    // Flat stretches: runs of one worn value; the other awake minutes give `usual`.
    let minutes = Int((endSec / interval).rounded(.up))
    func value(_ i: Int) -> Double? {
      guard let v = item(i), v > 0, cls(Double(i) * interval) != notWorn else { return nil }
      return v
    }
    var stretches: [FlatStretch] = []
    var inStretch = [Bool](repeating: false, count: minutes)
    var k = 0
    while k < minutes {
      let v = value(k)
      var j = k + 1
      while v != nil, j < minutes, value(j) == v { j += 1 }
      if let v, v >= flat.minMet, Double(j - k) * interval >= flat.minMinutes * 60 {
        stretches.append(FlatStretch(
          start: isoString(ms: t0 + Double(k) * interval * 1000), end: isoString(ms: t0 + Double(j) * interval * 1000), met: v))
        for m in k..<j { inStretch[m] = true }
      }
      k = j
    }
    var awake: [Double] = []
    for m in 0..<minutes {
      guard let v = value(m), !inStretch[m] else { continue }
      if let c = cls(Double(m) * interval), c < 50 { continue }  // class "2" and up are awake
      awake.append(max(0, v - 1))
    }
    awake.sort()
    let usual = awake.isEmpty ? 0 : awake[(awake.count - 1) / 2]
    return Activity(
      rest: rest.map(r1), active: active.map(r1), through: isoString(ms: min(t0 + endSec * 1000, nowMs)),
      stretches: stretches, usual: r1(usual))
  }

  // MARK: Workouts

  /// An Oura running workout counts as a run from this distance (method).
  public static let runMinMeters = 100.0  // science: decisions.md 2026-12-06

  /// Oura's workouts → run rows (running of 100 m or more) and workout rows.
  public static func mapWorkouts(_ list: [OuraRecord]) -> (runs: [OuraRecord], workouts: [OuraRecord]) {
    var runs: [OuraRecord] = []
    var workouts: [OuraRecord] = []
    for w in list {
      guard let start = w["start_datetime"]?.string, let end = w["end_datetime"]?.string,
        let s = parseMs(start), let e = parseMs(end)
      else { continue }
      let activity = w["activity"]?.string ?? "other"
      let duration = jsRound((e - s) / 1000)
      guard duration > 0 else { continue }
      let kcal = OuraJSON.of(w["calories"]?.number.map(jsRound))
      let dist = w["distance"]?.number
      let kind = WatchImport.classify(activity)
      if kind == "running", let dist, dist >= runMinMeters {
        runs.append([
          "started_at": .string(start), "ended_at": .string(end), "distance_m": .number(jsRound(dist)),
          "duration_s": .number(duration), "active_kcal": kcal, "oura_id": .of(w["id"]?.string),
        ])
      } else {
        workouts.append([
          "kind": .string(kind), "activity": .string(activity), "started_at": .string(start), "ended_at": .string(end),
          "duration_s": .number(duration), "distance_m": .of(dist.map(jsRound)), "active_kcal": kcal,
          "intensity": .of(w["intensity"]?.string), "oura_id": .of(w["id"]?.string),
        ])
      }
    }
    return (runs, workouts)
  }

  /// Stored Oura workouts of a window that Oura no longer has (edited or
  /// deleted there): their start times, to remove.
  public static func staleStarts(stored: [String], fetched: [String]) -> [String] {
    let keep = Set(fetched.compactMap(parseMs))
    return stored.filter { s in parseMs(s).map { !keep.contains($0) } ?? true }
  }

  // MARK: Shown change

  /// Columns of an Oura run or workout that the screens show.
  public static let workoutFields = ["duration_s", "distance_m", "active_kcal"]

  /// Whether a sync changed a number a screen shows: an Oura day, run or
  /// workout (timestamps by instant, numbers within the rounding of
  /// integer columns).
  public static func shownChange(old: Tables, next: Tables) -> Bool {
    !sameRows(old.days, next.days, key: "day", fields: dayFields)
      || !sameRows(old.runs, next.runs, key: "started_at", fields: workoutFields)
      || !sameRows(old.workouts, next.workouts, key: "started_at", fields: workoutFields)
  }

  static func sameRows(_ existing: [OuraRecord], _ next: [OuraRecord], key: String, fields: [String]) -> Bool {
    next.allSatisfy { n in
      guard let e = existing.first(where: { sameValue($0[key], n[key]) }) else { return false }
      return fields.allSatisfy { sameValue(e[$0], n[$0]) }
    }
  }

  static func sameValue(_ a: OuraJSON?, _ b: OuraJSON?) -> Bool {
    let a = a ?? .null
    let b = b ?? .null
    if a == .null || b == .null { return a == b }
    if a.number != nil || b.number != nil { return abs(jsNumber(a) - jsNumber(b)) <= 0.5 }
    if let x = a.string, let y = b.string {
      if x.contains("T"), y.contains("T"), let tx = parseMs(x), let ty = parseMs(y) { return tx == ty }
      return x == y
    }
    if case .bool(let x) = a, case .bool(let y) = b { return x == y }
    return false  // objects and arrays: never the same one (JavaScript's ===)
  }

  /// JavaScript's Number() for the values a column holds.
  static func jsNumber(_ v: OuraJSON) -> Double {
    switch v {
    case .number(let x): return x
    case .bool(let b): return b ? 1 : 0
    case .string(let s):
      let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
      return t.isEmpty ? 0 : Double(t) ?? .nan
    default: return .nan
    }
  }
}
