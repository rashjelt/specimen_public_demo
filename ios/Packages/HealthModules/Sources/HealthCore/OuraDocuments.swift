// Every Oura record as Oura sends it (kept since Phase 14, your brief
// "keep everything"), and which days the phone fetches: a port of
// lib/oura/documents.ts and of the server's history walk in client.ts
// (local-first plan step 5). Pure.
import Foundation

public enum OuraDocuments {
  /// Collections read by date (start_date/end_date), from Oura's API spec
  /// (OpenAPI 1.42). Not ring_battery_level (not health data).
  public static let dateKinds = [
    "daily_sleep", "daily_readiness", "daily_activity", "sleep", "workout", "session", "tag", "enhanced_tag",
    "daily_spo2", "daily_stress", "daily_resilience", "daily_cardiovascular_age", "vO2_max", "sleep_time",
    "rest_mode_period",
  ]

  /// Collections under the daily and heartrate scopes, which every
  /// connection has: a 401 there means the token itself was refused.
  public static let coreKinds: Set<String> = [
    "daily_sleep", "daily_readiness", "daily_activity", "sleep", "daily_stress", "sleep_time", "rest_mode_period",
  ]

  /// All-day heart rate is kept one row per calendar day.
  public static let heartrateKind = "heartrate_day"

  /// The earliest day the history walk goes to when Oura gives no set-up
  /// day: the first Oura ring shipped in 2015 (a walk once reached 1989).
  public static let earliestDay = "2015-01-01"

  /// Days per history chunk: one chunk per fetch until the ring's first day.
  public static let historyChunkDays = 30

  /// One kept record.
  public struct Document: Equatable, Sendable {
    public let kind: String
    public let ouraId: String
    public let day: String?
    public let startAt: String?
    public let endAt: String?
    public let data: OuraRecord

    public init(kind: String, ouraId: String, day: String?, startAt: String?, endAt: String?, data: OuraRecord) {
      (self.kind, self.ouraId, self.day, self.startAt, self.endAt, self.data) = (kind, ouraId, day, startAt, endAt, data)
    }
  }

  private static func text(_ v: OuraJSON?) -> String? {
    guard let s = v?.string, !s.isEmpty else { return nil }
    return s
  }

  /// The first of these fields a record has: sleep has bedtime_*, workouts
  /// *_datetime, rest mode *_time.
  private static func first(_ x: OuraRecord, _ keys: [String]) -> String? {
    keys.lazy.compactMap { text(x[$0]) }.first
  }

  /// One row per record, unchanged. Oura's id identifies it; a record
  /// without one gets its day, else the kind (personal_info). A repeated id
  /// keeps the last record, in the first one's place.
  public static func documents(_ kind: String, _ records: [OuraRecord]) -> [Document] {
    var order: [String] = []
    var byId: [String: Document] = [:]
    for x in records {
      let day = text(x["day"])
      let id = text(x["id"]) ?? day ?? kind
      if byId[id] == nil { order.append(id) }
      byId[id] = Document(
        kind: kind, ouraId: id, day: day, startAt: first(x, ["bedtime_start", "start_datetime", "start_time", "timestamp"]),
        endAt: first(x, ["bedtime_end", "end_datetime", "end_time"]), data: x)
    }
    return order.map { byId[$0]! }
  }

  /// All-day heart rate → one row per calendar day (Helsinki): the samples
  /// as three parallel arrays (seconds since 1970, bpm, source), sorted by time.
  public static func heartrateDays(_ samples: [OuraRecord], timeZone: TimeZone = FoodDay.timeZone) -> [Document] {
    struct Sample {
      let t: Double
      let bpm: Double
      let source: String
    }
    var byDay: [String: [Sample]] = [:]
    for s in samples {
      guard let ts = text(s["timestamp"]), let ms = parseMs(ts), let bpm = s["bpm"]?.number else { continue }
      let day = FoodDay.dayKey(Date(timeIntervalSince1970: ms / 1000), timeZone: timeZone)
      byDay[day, default: []].append(Sample(t: jsRound(ms / 1000), bpm: bpm, source: s["source"]?.string ?? ""))
    }
    return byDay.keys.sorted().map { day in
      let list = byDay[day]!.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
      return Document(
        kind: heartrateKind, ouraId: day, day: day, startAt: isoString(ms: list.first!.t * 1000),
        endAt: isoString(ms: list.last!.t * 1000),
        data: [
          "t": .array(list.map { .number($0.t) }), "bpm": .array(list.map { .number($0.bpm) }),
          "source": .array(list.map { .string($0.source) }),
        ])
    }
  }

  /// The ring's first day: the earliest `set_up_at` of the rings (nil when Oura doesn't say).
  public static func ringStart(_ configs: [OuraRecord]) -> String? {
    configs.compactMap { text($0["set_up_at"]).map { String($0.prefix(10)) } }.min()
  }

  /// The next history chunk, going back from `historyFrom` (the earliest
  /// day kept so far; nil: from the regular fetch's window, today − 3).
  /// Stops at the ring's first day (or `earliestDay`); nil when done.
  public static func nextHistoryChunk(historyFrom: String?, today: String, ringFirst: String?) -> (start: String, end: String)? {
    let first = ringFirst.map { $0 > earliestDay ? $0 : earliestDay } ?? earliestDay
    let end = FoodDay.addDays(historyFrom ?? FoodDay.addDays(today, -OuraMap.syncDays), -1)
    if end < first { return nil }
    let start = FoodDay.addDays(end, -(historyChunkDays - 1))
    return (start < first ? first : start, end)
  }

  /// After a month kept without errors: on to the month before; done once
  /// Oura gives no set-up day and a month every readable collection
  /// answered came back empty (nothing readable is no proof of an empty month).
  public static func historyDone(saved: Int, readable: Int, ringFirst: String?) -> Bool {
    saved == 0 && readable > 0 && ringFirst == nil
  }

  // MARK: Which days the phone fetches

  /// Days back the next fetch reaches (plus tomorrow): 120 until the first
  /// long fetch has run (the evening activity estimate's history); else back
  /// to the day of the last fetch, so days the app wasn't opened are filled;
  /// at least `OuraMap.syncDays`.
  public static func fetchDays(today: String, lastFetchDay: String?, backfilled: Bool) -> Int {
    guard backfilled else { return OuraMap.firstSyncDays }
    guard let last = lastFetchDay, last < today else { return OuraMap.syncDays }
    return max(OuraMap.syncDays, daysBetween(last, today))
  }

  /// Whole days from `a` to `b` ("YYYY-MM-DD").
  public static func daysBetween(_ a: String, _ b: String) -> Int {
    guard let x = FoodDay.dayNumber(a), let y = FoodDay.dayNumber(b) else { return 0 }
    return y - x
  }
}

extension OuraJSON {
  /// The value as JSON text, keys sorted (as the phone keeps jsonb).
  public var jsonText: String {
    String(decoding: (try? JSONSerialization.data(withJSONObject: foundation, options: [.sortedKeys, .fragmentsAllowed])) ?? Data("null".utf8), as: UTF8.self)
  }

  /// Foundation's form, for JSONSerialization.
  var foundation: Any {
    switch self {
    case .null: NSNull()
    case .bool(let b): b
    case .number(let x): x.rounded() == x && abs(x) < 1e15 ? Int64(x) as Any : x
    case .string(let s): s
    case .array(let a): a.map(\.foundation)
    case .object(let o): o.mapValues(\.foundation)
    }
  }
}
