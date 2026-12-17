// syncOura's writes (OuraMap.swift maps the records): what a sync read,
// the stored rows, and how the two are matched and merged. Checked against
// ios/Fixtures/oura-map.json (OuraMapTests).
import Foundation

extension OuraMap {
  // MARK: Matching (syncOura's writes)

  /// What a sync read from Oura; `workout` nil when the connection may not read workouts.
  public struct Records: Sendable {
    public var dailySleep: [OuraRecord]
    public var readiness: [OuraRecord]
    public var activity: [OuraRecord]
    public var sleep: [OuraRecord]
    public var workout: [OuraRecord]?
    public init(dailySleep: [OuraRecord], readiness: [OuraRecord], activity: [OuraRecord], sleep: [OuraRecord], workout: [OuraRecord]?) {
      (self.dailySleep, self.readiness, self.activity, self.sleep, self.workout) = (dailySleep, readiness, activity, sleep, workout)
    }
  }

  /// The stored rows: Oura's days, and every run and workout (any source).
  public struct Tables: Equatable, Sendable {
    public var days: [OuraRecord]
    public var runs: [OuraRecord]
    public var workouts: [OuraRecord]
    public init(days: [OuraRecord], runs: [OuraRecord], workouts: [OuraRecord]) {
      (self.days, self.runs, self.workouts) = (days, runs, workouts)
    }
  }

  /// syncOura's writes on the stored rows: Oura's runs and workouts matched
  /// on start time (as instants) and updated, or added; Oura's workouts from
  /// the window's first midnight that Oura no longer has removed (only when
  /// workouts could be read); each day's row replaced column by column, then
  /// its half hours. Columns a write doesn't name are kept (a row's id).
  /// `changed`: a number a screen shows differs from what was stored.
  /// `activeMet`: the fixed web fixture's cases run at the web's 2 MET.
  public static func sync(
    _ records: Records, into stored: Tables, today: String, days: Int, nowMs: Double,
    timeZone: TimeZone = FoodDay.timeZone, activeMet: Double = activeMetWithoutClass
  ) -> (tables: Tables, changed: Bool) {
    let start = FoodDay.addDays(today, -days)
    let w = mapWorkouts(records.workout ?? [])
    let rows = mergeDays(
      dailySleep: records.dailySleep, readiness: records.readiness, activity: records.activity, sleep: records.sleep,
      from: start)
    let halves: [OuraRecord] = records.activity.compactMap { a in
      guard let day = a["day"]?.string, let h = activityHalfHours(a, timeZone: timeZone, nowMs: nowMs, activeMet: activeMet) else {
        return nil
      }
      return [
        "day": .string(day),
        "activity_halfhours": .object(["rest": .array(h.rest.map(OuraJSON.number)), "active": .array(h.active.map(OuraJSON.number))]),
        "activity_through": .string(h.through),
        "flat_stretches": .object([
          "stretches": .array(h.stretches.map { .object(["start": .string($0.start), "end": .string($0.end), "met": .number($0.met)]) }),
          "usual": .number(h.usual),
        ]),
      ]
    }
    let isOura = { (r: OuraRecord) in r["source"]?.string == "oura" }
    func startMs(_ r: OuraRecord) -> Double? { r["started_at"]?.string.flatMap(parseMs) }
    let since = parseMs("\(FoodDay.addDays(start, -1))T00:00:00Z")!
    let dayKeys = Set(rows.compactMap { $0["day"]?.string })
    let recent = { (r: OuraRecord) in isOura(r) && (startMs(r) ?? -.infinity) >= since }
    let changed = shownChange(
      old: Tables(
        days: stored.days.filter { $0["day"]?.string.map(dayKeys.contains) ?? false },
        runs: stored.runs.filter(recent), workouts: stored.workouts.filter(recent)),
      next: Tables(days: rows, runs: w.runs, workouts: w.workouts))

    var out = stored
    func upsert(_ table: inout [OuraRecord], _ new: [OuraRecord], same: (OuraRecord, OuraRecord) -> Bool) {
      for n in new {
        if let i = table.firstIndex(where: { same($0, n) }) {
          table[i].merge(n) { $1 }
        } else {
          table.append(n)
        }
      }
    }
    let sameStart = { (a: OuraRecord, b: OuraRecord) in isOura(a) && isOura(b) && startMs(a) != nil && startMs(a) == startMs(b) }
    let sameDay = { (a: OuraRecord, b: OuraRecord) in a["day"] != nil && a["day"] == b["day"] }
    let ouraSource: OuraRecord = ["source": .string("oura")]
    upsert(&out.runs, w.runs.map { $0.merging(ouraSource) { $1 } }, same: sameStart)
    upsert(&out.workouts, w.workouts.map { $0.merging(ouraSource) { $1 } }, same: sameStart)
    if records.workout != nil {
      let from = epochMs(FoodDay.start(of: start, timeZone: timeZone, rolloverHours: 0))
      func prune(_ table: inout [OuraRecord], fetched: [OuraRecord]) {
        let stored = table.filter { isOura($0) && (startMs($0) ?? -.infinity) >= from }.compactMap { $0["started_at"]?.string }
        let gone = Set(staleStarts(stored: stored, fetched: fetched.compactMap { $0["started_at"]?.string }).compactMap(parseMs))
        table.removeAll { isOura($0) && startMs($0).map(gone.contains) ?? false }
      }
      prune(&out.runs, fetched: w.runs)
      prune(&out.workouts, fetched: w.workouts)
    }
    let syncedAt: OuraRecord = ["synced_at": .string(isoString(ms: nowMs))]
    upsert(&out.days, rows.map { $0.merging(syncedAt) { $1 } }, same: sameDay)
    upsert(&out.days, halves, same: sameDay)
    return (out, changed)
  }
}
