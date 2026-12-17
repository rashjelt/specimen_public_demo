// Nights out, as far as their ends go (Readiness.swift marks the nights
// they ended): when a night out ends (sleep, a tap, 3 h after the last log
// or set by hand), and the parsed times it's resolved against. Checked in
// FixtureTests.
import Foundation

// MARK: - Nights out, as far as their ends go

public struct NightRow: Sendable, Equatable {
  public let id: String
  public let day: String
  public let startedAt: String
  public let endedAt: String?
  public let resumedAt: String?
  public let endAt: String?
  /// sleep | tap | auto | manual
  public let endSource: String?
  public let confirmedAt: String?
  public let noSleep: Bool

  public init(
    id: String, day: String, startedAt: String, endedAt: String?, resumedAt: String?, endAt: String?,
    endSource: String?, confirmedAt: String?, noSleep: Bool
  ) {
    self.id = id
    self.day = day
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.resumedAt = resumedAt
    self.endAt = endAt
    self.endSource = endSource
    self.confirmedAt = confirmedAt
    self.noSleep = noSleep
  }
}

public struct NightEnd: Sendable, Equatable {
  public let at: String
  public let source: String
}

public struct NightInfo: Sendable, Equatable {
  public let row: NightRow
  public let end: NightEnd?
  public let logs: [String]
  public let sleepOnset: String?
}

public enum NightsOut {
  public static let autoEndHours = 3.0  // science: decisions.md 2026-12-06
  public static let sleepWithinHours = 20.0  // science: decisions.md 2026-12-06
  /// The morning after: Oura's minute data this long past the end with no
  /// sleep means none is coming.
  public static let noSleepDataHours = 3.0  // science: decisions.md 2026-12-06
  /// "Didn't sleep" offers the last log + this (NIGHT.noSleepDefaultMin).
  public static let noSleepDefaultMin = 60.0  // science: decisions.md 2026-12-06
  static let openNightMaxMs = 30 * Stats.hourMs  // science: decisions.md 2026-12-06

  /// The last log while the night was on (ms), up to the first 3-hour gap.
  public static func lastActiveLog(_ startedAt: String, _ endedAt: String?, _ logs: [String], _ resumedAt: String?) -> Double {
    var last = max(parseMs(startedAt) ?? 0, resumedAt.flatMap(parseMs) ?? -Double.infinity)
    let tap = endedAt.flatMap(parseMs) ?? Double.infinity
    let times = logs.compactMap(parseMs).filter { $0 >= last }.sorted()
    for t in times {
      if t > tap || t - last >= autoEndHours * Stats.hourMs { break }
      last = t
    }
    return last
  }

  /// When the night ends, or nil while it's still on.
  public static func end(_ night: NightRow, logs: [String], sleepOnset: String?, now: Double) -> NightEnd? {
    if night.endSource == "manual", let at = night.endAt { return NightEnd(at: at, source: "manual") }
    let last = lastActiveLog(night.startedAt, night.endedAt, logs, night.resumedAt)
    let onset = sleepOnset ?? (night.endSource == "sleep" ? night.endAt : nil)
    if let onset, let t = parseMs(onset) { return NightEnd(at: isoString(ms: max(t, last)), source: "sleep") }
    if let tap = night.endedAt { return NightEnd(at: tap, source: "tap") }
    let auto = last + autoEndHours * Stats.hourMs
    return now >= auto ? NightEnd(at: isoString(ms: auto), source: "auto") : nil
  }

  public static func resolve(_ row: NightRow, logs: [String], onsets: [String?], now: Double) -> NightInfo {
    resolve([row], times: NightTimes(logs: logs, onsets: onsets), now: now)[0]
  }

  /// Many nights against the same logs and sleeps: the times are parsed
  /// once and each night finds its own by binary search, not a scan of
  /// every log (a year of logs took 0.3 s for 52 nights, 2026-11-12).
  public static func resolve(_ rows: [NightRow], times: NightTimes, now: Double) -> [NightInfo] {
    rows.map { row in
      let start = parseMs(row.startedAt) ?? 0
      let own = times.logs(from: start, before: start + openNightMaxMs)
      let onset = parseMs(row.startedAt).flatMap { times.onset(after: $0, within: sleepWithinHours * Stats.hourMs) }
      return NightInfo(row: row, end: end(row, logs: own, sleepOnset: onset, now: now), logs: own, sleepOnset: onset)
    }
  }

  /// Times that keep a night on: food (unless only supplement foods),
  /// caffeine and nicotine.
  public static func logTimes(food: [(eatenAt: String?, substances: [String?])], intake: [(substance: String, takenAt: String)])
    -> [String]
  {
    food.compactMap { e in
      guard let at = e.eatenAt else { return nil }
      let supplementOnly = !e.substances.isEmpty && e.substances.allSatisfy { $0 == "supplement" }
      return supplementOnly ? nil : at
    } + intake.compactMap { ["caffeine", "nicotine"].contains($0.substance) ? $0.takenAt : nil }
  }
}

/// Timestamps parsed once and kept sorted, each with its place in the
/// input: a range is a binary search (O(log n)), not a scan that parses
/// every text again, and still comes back in input order.
public struct TimeIndex: Sendable {
  /// Sorted (ms, then input position); texts that don't parse are left out.
  let ms: [Double]
  let order: [Int]

  public init(_ times: [String?]) { self.init(ms: times.map { $0.flatMap(parseMs) }) }

  /// Times already parsed (ms; nil = left out).
  public init(ms times: [Double?]) {
    let parsed = times.enumerated().compactMap { i, t in t.map { (ms: $0, i: i) } }
      .sorted { $0.ms != $1.ms ? $0.ms < $1.ms : $0.i < $1.i }
    ms = parsed.map(\.ms)
    order = parsed.map(\.i)
  }

  /// The first position whose time is ≥ t (> t when `strict`).
  func bound(_ t: Double, strict: Bool = false) -> Int {
    var lo = 0
    var hi = ms.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if strict ? ms[mid] <= t : ms[mid] < t { lo = mid + 1 } else { hi = mid }
    }
    return lo
  }

  /// Input positions of the times in [from, to) ([from, to] when
  /// `through`), in input order.
  public func positions(from: Double, to: Double, through: Bool = false) -> [Int] {
    // A NaN bound matches nothing, as a comparison with it would.
    if from.isNaN || to.isNaN { return [] }
    let a = bound(from)
    let b = bound(to, strict: through)
    return a < b ? order[a..<b].sorted() : []
  }

  /// The earliest time after `t` (strictly), if any.
  public func first(after t: Double) -> Double? {
    let i = bound(t, strict: true)
    return i < ms.count ? ms[i] : nil
  }
}

/// The logs and sleep onsets nights out are resolved against, parsed once.
public struct NightTimes: Sendable {
  let logTexts: [String]
  let logIndex: TimeIndex
  let onsets: TimeIndex

  public init(logs: [String], onsets: [String?]) {
    logTexts = logs
    logIndex = TimeIndex(logs)
    self.onsets = TimeIndex(onsets)
  }

  /// The logs in [from, before), in input order.
  func logs(from: Double, before: Double) -> [String] { logIndex.positions(from: from, to: before).map { logTexts[$0] } }

  /// The first onset after `t0` within `within` ms.
  func onset(after t0: Double, within: Double) -> String? {
    guard let t = onsets.first(after: t0), t <= t0 + within else { return nil }
    return isoString(ms: t)
  }
}
