// Fixed answers (ios/Fixtures/oura-map.json, made by scripts/oura-fixture.mts
// from lib/oura's syncOura and map.ts): for each case the requests, and the
// rows after the sync from the rows before, must come out exactly the same.
import Foundation
import Testing

@testable import HealthCore

private struct OuraFixture: Decodable {
  struct Request: Decodable, Sendable {
    let path: String
    let start_date: String
    let end_date: String
  }
  struct Tables: Decodable, Sendable {
    let oura_daily: [OuraRecord]
    let runs: [OuraRecord]
    let workouts: [OuraRecord]
  }
  struct Case: Decodable, Sendable {
    let name: String
    let now: String
    let days: Int
    let requests: [Request]
    let records: [String: OuraJSON]
    let before: Tables
    let after: Tables
    let changed: Bool
  }
  let timeZone: String
  let cases: [Case]

  static let shared: OuraFixture = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // HealthCoreTests
      .deletingLastPathComponent()  // Tests
      .deletingLastPathComponent()  // HealthModules
      .deletingLastPathComponent()  // Packages
      .deletingLastPathComponent()  // ios
      .appendingPathComponent("Fixtures/oura-map.json")
    return try! JSONDecoder().decode(OuraFixture.self, from: Data(contentsOf: url))
  }()
}

/// The web's line for a minute without a class, which the fixture was made
/// with (the app's is 1.5 MET since 2026-12-08: the sleep plan's step D).
let webActiveMet = 2.0

private func list(_ v: OuraJSON?) -> [OuraRecord]? {
  guard case .array(let items)? = v else { return nil }  // "not granted"
  return items.map { if case .object(let o) = $0 { o } else { [:] } }
}

/// Rows in a fixed order: days by day, runs and workouts by start instant.
private func sorted(_ rows: [OuraRecord]) -> [OuraRecord] {
  rows.sorted {
    if let a = $0["day"]?.string, let b = $1["day"]?.string { return a < b }
    return parseMs($0["started_at"]?.string ?? "") ?? 0 < parseMs($1["started_at"]?.string ?? "") ?? 0
  }
}

@Suite struct OuraMapTests {
  fileprivate static let cases = OuraFixture.shared.cases

  @Test("Fixture's time zone is the app's") func timeZone() {
    #expect(TimeZone(identifier: OuraFixture.shared.timeZone) == FoodDay.timeZone)
  }

  @Test("Windows: days back to tomorrow, sleep from the day before", arguments: cases)
  fileprivate func requests(_ c: OuraFixture.Case) {
    let today = FoodDay.dayKey(Timestamp.parse(c.now)!)
    let got = OuraMap.requests(today: today, days: c.days)
    #expect(got.map(\.path) == c.requests.map(\.path))
    #expect(got.map(\.startDate) == c.requests.map(\.start_date))
    #expect(got.map(\.endDate) == c.requests.map(\.end_date))
  }

  @Test("The sync's days: the constants the fixture was made with")
  func days() {
    #expect(Self.cases.first { $0.name == "first sync" }?.days == OuraMap.firstSyncDays)
    #expect(Self.cases.first { $0.name == "normal" }?.days == OuraMap.syncDays)
  }

  @Test("Rows after the sync, from the rows before", arguments: cases)
  fileprivate func rows(_ c: OuraFixture.Case) {
    let records = OuraMap.Records(
      dailySleep: list(c.records["daily_sleep"])!, readiness: list(c.records["daily_readiness"])!,
      activity: list(c.records["daily_activity"])!, sleep: list(c.records["sleep"])!,
      workout: list(c.records["workout"]))
    let now = Timestamp.parse(c.now)!
    let (after, changed) = OuraMap.sync(
      records, into: OuraMap.Tables(days: c.before.oura_daily, runs: c.before.runs, workouts: c.before.workouts),
      today: FoodDay.dayKey(now), days: c.days, nowMs: epochMs(now), activeMet: webActiveMet)
    #expect(changed == c.changed, "\(c.name): changed")
    for (got, want, table) in [
      (after.days, c.after.oura_daily, "oura_daily"), (after.runs, c.after.runs, "runs"),
      (after.workouts, c.after.workouts, "workouts"),
    ] {
      let (g, w) = (sorted(got), sorted(want))
      #expect(g.count == w.count, "\(c.name): \(table) count")
      for (a, b) in zip(g, w) {
        for key in Set(a.keys).union(b.keys) where a[key] != b[key] {
          Issue.record("\(c.name): \(table) \(b["day"] ?? b["started_at"] ?? .null) \(key)")
        }
      }
    }
  }
}

/// A minute Oura gives a MET but no class counts as active from 1.5 MET
/// (the sleep plan's step D, 10a; by hand in decisions.md 2026-12-08 step D):
/// one minute at 1.7 MET from 04:00 Helsinki is (1.7 − 1) × 1 = 0.7
/// MET-minutes in the first half hour's active, none at rest; 1.4 MET goes
/// to rest (0.4).
@Test func aMinuteWithoutAClassIsActiveFrom1_5Met() throws {
  let helsinki = TimeZone(identifier: "Europe/Helsinki")!
  func doc(_ met: Double) -> OuraRecord {
    ["met": .object(["interval": .number(60), "timestamp": .string("2026-11-05T04:00:00.000+02:00"), "items": .array([.number(met)])])]
  }
  let active = try #require(OuraMap.activityHalfHours(doc(1.7), timeZone: helsinki))
  #expect(active.active[0] == 0.7 && active.rest[0] == 0)
  let rest = try #require(OuraMap.activityHalfHours(doc(1.4), timeZone: helsinki))
  #expect(rest.rest[0] == 0.4 && rest.active[0] == 0)
}

extension OuraFixture.Case: CustomTestStringConvertible {
  var testDescription: String { name }
}
