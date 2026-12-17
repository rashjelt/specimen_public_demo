// The phone's own Oura fetch (local-first step 5): each fixed case of
// ios/Fixtures/oura-map.json (made by the server's syncOura) through the real
// fetch and the phone's database, the days the app wasn't opened, Oura's
// refusal and no connection, and the server's archive downloaded once.
import Foundation
import GRDB
import Testing

@testable import HealthCore
@testable import HealthData

private struct Fixture: Decodable {
  struct Request: Decodable {
    let path: String
    let start_date: String
    let end_date: String
  }
  struct Tables: Decodable {
    let oura_daily: [OuraRecord]
    let runs: [OuraRecord]
    let workouts: [OuraRecord]
  }
  struct Case: Decodable {
    let name: String
    let now: String
    let days: Int
    let requests: [Request]
    let records: [String: OuraJSON]
    let before: Tables
    let after: Tables
  }
  let cases: [Case]

  static let shared: Fixture = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/oura-map.json")
    return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
  }()
}

/// Oura's API, answered from lists by path, every request kept.
private final class FakeOura: @unchecked Sendable {
  private let lock = NSLock()
  private var seen: [URLComponents] = []
  var lists: [String: [OuraRecord]] = [:]
  /// A status (or, with 0, no connection at all) for a path.
  var fail: [String: Int] = [:]

  var requests: [URLComponents] { lock.withLock { seen } }

  func transport(_ request: URLRequest) async throws -> (Data, URLResponse) {
    let url = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
    let path = url.path.split(separator: "/").last.map(String.init) ?? ""
    lock.withLock { seen.append(url) }
    if let status = lock.withLock({ fail[path] }) {
      if status == 0 { throw URLError(.notConnectedToInternet) }
      return (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
    let body: OuraJSON =
      path == "personal_info" ? .object(["id": .string("me")]) : .object(["data": .array((lock.withLock { lists[path] } ?? []).map(OuraJSON.object))])
    return (Data(body.jsonText.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
  }

  /// The first request's (the days; every kind's come after).
  func params(_ path: String) -> [String: String]? {
    requests.first { $0.path.hasSuffix("/\(path)") }.map {
      Dictionary(uniqueKeysWithValues: ($0.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
  }
}

private func fetch(_ database: LocalDatabase, _ oura: FakeOura, token: OuraTokenAnswer = .token("t"), days: Int? = nil, now: Date)
  async throws -> OuraFetch.Outcome?
{
  try await OuraFetch.run(database: database, token: { token }, transport: oura.transport, days: days, now: now)
}

/// A connected phone: the long first fetch done, the history walk done,
/// last fetched at `lastFetch`.
private func connected(_ database: LocalDatabase, lastFetch: String?) throws {
  try database.writer.write { db in
    try insert(
      db, "oura_connection",
      json: #"[{"user_id":"00000000-0000-0000-0000-000000000001","connected_at":"2026-01-01T00:00:00+00:00","last_sync_at":\#(lastFetch.map { "\"\($0)\"" } ?? "null"),"activity_backfill_at":"2026-01-01T00:00:00+00:00","history_from":"2025-01-01","history_done_at":"2026-01-01T00:00:00+00:00"}]"#
    )
  }
}

@Suite struct OuraFetchTests {
  /// The server's sync's fixed answers, through the phone's fetch and database.
  @Test(arguments: Fixture.shared.cases.map(\.name))
  func fixtureCaseThroughThePhone(_ name: String) async throws {
    let c = Fixture.shared.cases.first { $0.name == name }!
    let database = try memoryDatabase()
    try connected(database, lastFetch: nil)
    try await database.writer.write { db in
      for (table, rows) in [("oura_daily", c.before.oura_daily), ("runs", c.before.runs), ("workouts", c.before.workouts)] {
        let filled = rows.map { r -> OuraJSON in
          var r = r
          r["user_id"] = .string(database.userId)
          if table != "oura_daily", r["id"] == nil { r["id"] = .string(UUID().uuidString.lowercased()) }
          r["created_at"] = r["created_at"] ?? .string("2026-11-01T00:00:00+00:00")
          if table == "oura_daily" { r["raw"] = r["raw"] ?? .object([:]); r["synced_at"] = r["synced_at"] ?? .string("2026-11-01T00:00:00+00:00") }
          return .object(r)
        }
        if !filled.isEmpty { try insert(db, table, json: OuraJSON.array(filled).jsonText) }
      }
    }
    let oura = FakeOura()
    for (path, list) in c.records {
      if case .array(let items) = list {
        oura.lists[path] = items.compactMap { if case .object(let o) = $0 { o } else { nil } }
      } else {
        oura.fail[path] = 401  // "not granted"
      }
    }
    let now = Date(timeIntervalSince1970: parseMs(c.now)! / 1000)
    try await fetch(database, oura, days: c.days, now: now)
    for r in c.requests {
      #expect(oura.params(r.path) == ["start_date": r.start_date, "end_date": r.end_date], "\(r.path)")
    }
    // The half hours as HealthCore splits them at the app's 1.5 MET for a
    // minute without a class (the fixture's 2 MET is checked in OuraMapTests).
    func list(_ v: OuraJSON?) -> [OuraRecord]? {
      guard case .array(let items)? = v else { return nil }
      return items.map { if case .object(let o) = $0 { o } else { [:] } }
    }
    let core = OuraMap.sync(
      OuraMap.Records(
        dailySleep: list(c.records["daily_sleep"])!, readiness: list(c.records["daily_readiness"])!,
        activity: list(c.records["daily_activity"])!, sleep: list(c.records["sleep"])!, workout: list(c.records["workout"])),
      into: OuraMap.Tables(days: c.before.oura_daily, runs: c.before.runs, workouts: c.before.workouts),
      today: FoodDay.dayKey(now), days: c.days, nowMs: epochMs(now)
    ).tables.days
    // Every column the fixture names, compared as the server's sync left it.
    try await database.writer.read { db in
      for (table, key, want) in [("oura_daily", "day", c.after.oura_daily), ("runs", "started_at", c.after.runs), ("workouts", "started_at", c.after.workouts)] {
        let have = try Row.fetchAll(db, sql: "SELECT * FROM \(table)").map { LocalDatabase.record($0, table: table, skip: []) }
        #expect(have.count == want.count, "\(table)")
        for w in want {
          let h = have.first { OuraMap.sameValue($0[key], w[key]) && (table == "oura_daily" || $0["source"] == w["source"]) }
          #expect(h != nil, "\(table) \(w[key]!)")
          for (column, fixtureValue) in w where column != "id" && column != key {
            if column == "synced_at", table == "oura_daily" { continue }  // the fetch's own time
            let value =
              table == "oura_daily" && column == "activity_halfhours"
              ? core.first { OuraMap.sameValue($0["day"], w["day"]) }?[column] ?? fixtureValue : fixtureValue
            #expect(h?[column] == value || OuraMap.sameValue(h?[column], value), "\(table) \(w[key]!) \(column)")
          }
        }
      }
    }
  }

  /// Ten days without opening the app: the fetch reaches back to the last one.
  @Test func daysTheAppWasntOpenedAreFetched() async throws {
    let database = try memoryDatabase()
    try connected(database, lastFetch: "2026-11-10T09:00:00+00:00")
    let oura = FakeOura()
    oura.lists["daily_activity"] = (0...10).map { ["day": .string(FoodDay.addDays("2026-11-10", $0)), "steps": .number(Double(1000 + $0))] }
    let now = Date(timeIntervalSince1970: parseMs("2026-11-20T08:00:00Z")! / 1000)
    let outcome = try await fetch(database, oura, now: now)
    #expect(oura.params("daily_activity")?["start_date"] == "2026-11-10")
    #expect(outcome == .init(days: 11, changed: true))
    let days = try await database.writer.read { try String.fetchAll($0, sql: "SELECT day FROM oura_daily ORDER BY day") }
    #expect(days.count == 11 && days.first == "2026-11-10")
    // A minute later: too fresh, nothing asked.
    let asked = oura.requests.count
    #expect(try await fetch(database, oura, now: now.addingTimeInterval(30)) == nil)
    #expect(oura.requests.count == asked)
    // The records are kept as sent; every kind once (due), not again 31 minutes on... until 30 minutes pass.
    let kept = try await database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM oura_documents WHERE kind = 'daily_activity'") }
    #expect(kept == 11)
  }

  @Test func ourasRefusalAsksToReconnectAndOfflineRecordsNothing() async throws {
    let database = try memoryDatabase()
    try connected(database, lastFetch: "2026-11-19T09:00:00+00:00")
    let oura = FakeOura()
    let now = Date(timeIntervalSince1970: parseMs("2026-11-20T08:00:00Z")! / 1000)
    oura.fail["daily_sleep"] = 0
    await #expect(throws: OuraRemoteError.offline) { try await fetch(database, oura, now: now) }
    var state = try #require(try database.ouraState())
    // 1794086400 is 2026-11-07T21:20Z; + 11 d 11 h 40 m = 992400 s.
    #expect(state.lastFetchAt == Date(timeIntervalSince1970: 1_795_078_800))
    #expect(Stored.date("2026-11-19T09:00:00.250Z") == Date(timeIntervalSince1970: 1_795_078_800.25))
    #expect(try lastError(database) == nil)
    oura.fail["daily_sleep"] = 401
    await #expect(throws: OuraRemoteError.self) { try await fetch(database, oura, now: now) }
    #expect(try lastError(database)?.contains("reconnect") == true)
    // The workout scope not granted (401) is no error.
    oura.fail = ["workout": 401]
    try await fetch(database, oura, now: now)
    #expect(try lastError(database) == nil)
    state = try #require(try database.ouraState())
    #expect(state.lastFetchAt == now)
    // The server refusing the stored sign-in.
    await #expect(throws: OuraRemoteError.self) {
      try await fetch(database, oura, token: .reconnect("Oura needs to be reconnected (x)"), days: 3, now: now)
    }
    #expect(try lastError(database) == "Oura needs to be reconnected (x)")
  }

  /// Disconnected on the server: the phone's row goes, Oura's days stay.
  @Test func notConnectedOnTheServerRemovesTheRow() async throws {
    let database = try memoryDatabase()
    try connected(database, lastFetch: nil)
    #expect(try await fetch(database, FakeOura(), token: .notConnected, now: Date()) == nil)
    #expect(try database.ouraState() == nil)
  }

  /// A walk not done yet: one month of history per fetch, the cursor moved.
  @Test func historyMovesAMonthPerFetch() async throws {
    let database = try memoryDatabase()
    try database.ouraConnected(now: Date(timeIntervalSince1970: 0))
    try await database.writer.write { try $0.execute(sql: "UPDATE oura_connection SET activity_backfill_at = '2026-01-01T00:00:00Z'") }
    let oura = FakeOura()
    oura.lists["tag"] = [["id": .string("t1"), "day": .string("2026-10-01")]]
    oura.lists["ring_configuration"] = [["id": .string("ring"), "set_up_at": .string("2025-06-01T10:00:00+00:00")]]
    let now = Date(timeIntervalSince1970: parseMs("2026-11-20T08:00:00Z")! / 1000)
    try await fetch(database, oura, now: now)
    #expect(try database.ouraState()?.historyFrom == "2026-10-18")
    #expect(try database.ouraState()?.historyDone == false)
    try await fetch(database, oura, now: now.addingTimeInterval(60))
    #expect(try database.ouraState()?.historyFrom == "2026-09-18")
  }

  private func lastError(_ database: LocalDatabase) throws -> String? {
    try database.writer.read { try String.fetchOne($0, sql: "SELECT last_error FROM oura_connection") }
  }
}

/// The server's archive as pages after a key.
private final class FakeArchive: OuraArchiveSource, @unchecked Sendable {
  let rows: [[String: Any]]
  var failAfter: Int?
  private var served = 0

  init(count: Int) {
    rows = (0..<count).map { i in
      ["user_id": "server-user", "kind": i % 2 == 0 ? "sleep" : "tag", "oura_id": String(format: "id-%03d", i), "day": "2026-01-01",
       "start_at": NSNull(), "end_at": NSNull(), "data": ["n": i], "synced_at": "2026-01-01T00:00:00+00:00"]
    }.sorted { ($0["kind"] as! String, $0["oura_id"] as! String) < ($1["kind"] as! String, $1["oura_id"] as! String) }
  }

  func ouraDocuments(after: OuraArchiveCursor?, limit: Int, count: Bool) async throws -> (data: Data, left: Int?) {
    if let failAfter, served >= failAfter { throw URLError(.notConnectedToInternet) }
    served += 1
    let rest = rows.filter { r in
      guard let after else { return true }
      return (r["kind"] as! String, r["oura_id"] as! String) > (after.kind, after.ouraId)
    }
    return (try JSONSerialization.data(withJSONObject: Array(rest.prefix(limit))), count ? rest.count : nil)
  }
}

@Suite struct OuraArchiveTests {
  /// Stopped offline, then resumed where it stopped; the phone's own newer record stays.
  @Test func resumesWhereItStoppedAndKeepsThePhonesRecords() async throws {
    let database = try memoryDatabase()
    try database.storeOuraDocuments(
      [.init(kind: "sleep", ouraId: "id-000", day: "2026-01-01", startAt: nil, endAt: nil, data: ["phone": .bool(true)])], now: Date())
    let source = FakeArchive(count: 25)
    source.failAfter = 2
    let stopped = await ServerDownloads.ouraArchive(from: source, into: database, pageSize: 10)
    #expect(stopped == PhotoDownload(done: 20, total: 25, failed: .offline))
    source.failAfter = nil
    #expect(await ServerDownloads.ouraArchive(from: source, into: database, pageSize: 10) == nil)
    let (count, phone, owner) = try await database.writer.read { db in
      (
        try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM oura_documents")!,
        try String.fetchOne(db, sql: "SELECT data FROM oura_documents WHERE oura_id = 'id-000'")!,
        try String.fetchSet(db, sql: "SELECT user_id FROM oura_documents")
      )
    }
    #expect(count == 25 && phone == #"{"phone":true}"# && owner == [database.userId])
    // Done: never asked again.
    source.failAfter = 0
    #expect(await ServerDownloads.ouraArchive(from: source, into: database, pageSize: 10) == nil)
  }
}
