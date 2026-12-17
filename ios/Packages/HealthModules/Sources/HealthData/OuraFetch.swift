// The phone fetches Oura itself (local-first plan step 5): an access token
// from the server's `token` action, then Oura's API v2 read as the server's
// sync did (lib/oura/client.ts, removed): the days from the last fetch (so
// days the app wasn't opened are filled), turned into oura_daily, runs and
// workouts by `OuraMap.sync`; every record kept as sent, every kind each
// 30 minutes and a month of history per fetch until the ring's first day.
import Foundation
import HealthCore

/// Oura's API v2 reads with one access token.
public struct OuraAPI: Sendable {
  public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

  static let base = URL(string: "https://api.ouraring.com/v2/usercollection")!
  /// Most pages a list read follows; more means a runaway next_token, an
  /// error rather than a silent cut.
  static let maxPages = 60

  enum Failure: Error, Equatable {
    /// 401: the token was refused (or, outside the core scopes, the scope isn't granted).
    case refused(String)
    /// 403: this connection may not read the collection.
    case forbidden(String)
    case failed(String)
    case offline
  }

  let token: String
  let transport: Transport

  func get(_ path: String, _ params: [String: String] = [:]) async throws -> Data {
    var url = URLComponents(url: Self.base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
    if !params.isEmpty { url.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
    var request = URLRequest(url: url.url!, timeoutInterval: 60)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await transport(request)
    } catch is URLError {
      throw Failure.offline
    }
    switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
    case 200..<300: return data
    case 401: throw Failure.refused("\(path): 401")
    case 403: throw Failure.forbidden("\(path): 403")
    case let status: throw Failure.failed("Oura \(path) failed (\(status))")
    }
  }

  /// Every page of a list read.
  func list(_ path: String, _ params: [String: String]) async throws -> [OuraRecord] {
    struct Page: Decodable {
      let data: [OuraRecord]?
      let next_token: String?
    }
    var out: [OuraRecord] = []
    var next: String?
    for _ in 0..<Self.maxPages {
      var q = params
      if let next { q["next_token"] = next }
      let data = try await get(path, q)
      guard let page = try? JSONDecoder().decode(Page.self, from: data) else {
        throw Failure.failed("Oura \(path): an answer that isn't a list")
      }
      out += page.data ?? []
      next = page.next_token.flatMap { $0.isEmpty ? nil : $0 }
      if next == nil { return out }
    }
    throw Failure.failed("Oura \(path): more than \(Self.maxPages) pages")
  }

  /// A collection by day (start_date, end_date).
  func days(_ path: String, _ start: String, _ end: String) async throws -> [OuraRecord] {
    try await list(path, ["start_date": start, "end_date": end])
  }

  /// A collection's records, or nil when this connection may not read it:
  /// a 403, or for a collection outside the core scopes also a 401 (Oura
  /// answers an ungranted scope with 401 since 2026-11-02). Any other
  /// failure throws, so a failed read is never taken for "nothing there".
  static func unlessNotReadable<T>(_ kind: String, _ read: () async throws -> T) async throws -> T? {
    do {
      return try await read()
    } catch Failure.forbidden {
      return nil
    } catch Failure.refused(_) where !OuraDocuments.coreKinds.contains(kind) && kind != "heartrate" {
      return nil
    }
  }
}

public enum OuraFetch {
  /// An open app asks every minute; a fetch younger than this is skipped.
  public static let freshFor: TimeInterval = 45
  /// Every kind of record is fetched this often while the app is open.
  public static let documentsEvery: TimeInterval = 30 * 60
  /// Sync now's window.
  public static let syncNowDays = 14

  public struct Outcome: Sendable, Equatable {
    /// Oura days fetched.
    public let days: Int
    /// A number a screen shows changed.
    public let changed: Bool
  }

  public typealias Token = @Sendable () async throws -> OuraTokenAnswer

  /// One fetch, when Oura is connected and the last one is over 45 s old
  /// (`days`: Sync now, at once over that many days). Nil when skipped.
  /// Offline throws `.offline` and records nothing: Settings keeps showing
  /// the last fetch, and the next minute tries again. Oura refusing the
  /// sign-in is recorded with "reconnect" (Settings shows Reconnect Oura).
  @discardableResult
  public static func run(
    database: LocalDatabase, token: Token, transport: @escaping OuraAPI.Transport = { try await URLSession.shared.data(for: $0) },
    days forced: Int? = nil, now: Date = Date()
  ) async throws -> Outcome? {
    guard let state = try database.ouraState() else { return nil }
    if forced == nil, let last = state.lastFetchAt, (0..<freshFor).contains(now.timeIntervalSince(last)) {
      return nil
    }
    let accessToken: String
    switch try await token() {
    case .token(let t): accessToken = t
    case .notConnected:
      // Disconnected elsewhere: the phone's row goes, its days stay.
      try database.ouraDisconnected()
      return nil
    case .reconnect(let message):
      try database.noteOuraError(message, now: now)
      throw OuraRemoteError.server(message)
    }
    let api = OuraAPI(token: accessToken, transport: transport)
    let outcome: Outcome
    do {
      outcome = try await fetchDays(api, database: database, state: state, forced: forced, now: now)
    } catch let failure as OuraAPI.Failure {
      throw try record(failure, database: database, now: now)
    }
    await keepEverything(api, database: database, state: state, now: now)
    return outcome
  }

  /// The days: Oura's five collections, `OuraMap.sync` on the phone's rows,
  /// written when a shown number changed (or on Sync now and the first long
  /// fetch); the records kept as sent.
  static func fetchDays(_ api: OuraAPI, database: LocalDatabase, state: OuraState, forced: Int?, now: Date) async throws -> Outcome {
    let today = FoodDay.dayKey(now)
    let days =
      forced
      ?? OuraDocuments.fetchDays(today: today, lastFetchDay: state.lastFetchAt.map { FoodDay.dayKey($0) }, backfilled: state.backfilled)
    let r = Dictionary(uniqueKeysWithValues: OuraMap.requests(today: today, days: days).map { ($0.path, $0) })
    func read(_ path: String) async throws -> [OuraRecord] {
      try await api.days(path, r[path]!.startDate, r[path]!.endDate)
    }
    async let dailySleep = read("daily_sleep")
    async let readiness = read("daily_readiness")
    async let activity = read("daily_activity")
    async let sleep = read("sleep")
    async let workout = OuraAPI.unlessNotReadable("workout") { try await read("workout") }
    let records = OuraMap.Records(
      dailySleep: try await dailySleep, readiness: try await readiness, activity: try await activity, sleep: try await sleep,
      workout: try await workout)
    let start = FoodDay.addDays(today, -days)
    let before = try database.ouraTables(start: start)
    let result = OuraMap.sync(records, into: before, today: today, days: days, nowMs: epochMs(now))
    if result.changed || forced != nil || !state.backfilled {
      try database.storeOura(before: before, after: result.tables, now: now)
    }
    try database.storeOuraDocuments(
      OuraDocuments.documents("daily_sleep", records.dailySleep) + OuraDocuments.documents("daily_readiness", records.readiness)
        + OuraDocuments.documents("daily_activity", records.activity) + OuraDocuments.documents("sleep", records.sleep)
        + OuraDocuments.documents("workout", records.workout ?? []), now: now)
    try database.noteOuraFetch(now: now)
    let count = OuraMap.mergeDays(
      dailySleep: records.dailySleep, readiness: records.readiness, activity: records.activity, sleep: records.sleep, from: start
    ).count
    return Outcome(days: count, changed: result.changed)
  }

  /// A failed read: offline as it is, anything else recorded for Settings.
  static func record(_ failure: OuraAPI.Failure, database: LocalDatabase, now: Date) throws -> OuraRemoteError {
    let message: String
    switch failure {
    case .offline: return .offline
    case .refused(let detail): message = "Oura needs to be reconnected (\(detail))"
    case .forbidden(let m), .failed(let m): message = m
    }
    try database.noteOuraError(message, now: now)
    return .server(message)
  }

  // MARK: Every record (Phase 14: keep everything)

  /// Every kind of record of the last days each 30 minutes, then one month
  /// of history until the ring's first day. A failure is recorded, never
  /// thrown: the days above are already in.
  static func keepEverything(_ api: OuraAPI, database: LocalDatabase, state: OuraState, now: Date) async {
    let today = FoodDay.dayKey(now)
    do {
      let last = try database.ouraDocumentsAt()
      let due = last.map { now.timeIntervalSince($0) >= documentsEvery || $0 > now } ?? true
      guard due || !state.historyDone else { return }
      let rings: [OuraRecord]
      if due {
        rings = try await keep(api, database: database, from: FoodDay.addDays(today, -OuraMap.syncDays), to: FoodDay.addDays(today, 1), now: now).rings
        try database.noteOuraDocuments(now: now)
      } else {
        rings = try await OuraAPI.unlessNotReadable("ring_configuration") { try await api.list("ring_configuration", [:]) } ?? []
      }
      guard !state.historyDone else { return }
      let ringFirst = OuraDocuments.ringStart(rings)
      guard let chunk = OuraDocuments.nextHistoryChunk(historyFrom: state.historyFrom, today: today, ringFirst: ringFirst) else {
        try database.noteOuraHistoryDone(now: now)
        return
      }
      let past = try await keep(api, database: database, from: chunk.start, to: chunk.end, now: now)
      if OuraDocuments.historyDone(saved: past.saved, readable: past.readable, ringFirst: ringFirst) {
        try database.noteOuraHistoryDone(now: now)
      } else {
        // The cursor moves only after a month kept without errors.
        try database.noteOuraHistory(from: chunk.start, done: false, now: now)
      }
    } catch OuraAPI.Failure.offline {
    } catch {
      let detail: String
      switch error {
      case OuraAPI.Failure.refused(let m), OuraAPI.Failure.forbidden(let m), OuraAPI.Failure.failed(let m): detail = m
      default: detail = String(describing: error)
      }
      try? database.noteOuraError("Saving all Oura data: \(detail)", now: now)
    }
  }

  /// Every record from `from` to `to` (days) as sent, all-day heart rate one
  /// row per day, the rings and personal info; nothing kept unless every
  /// readable collection answered. `saved`: the dated records (rings and
  /// personal info come back for any month); `readable`: collections read.
  static func keep(_ api: OuraAPI, database: LocalDatabase, from: String, to: String, now: Date) async throws -> (
    saved: Int, readable: Int, rings: [OuraRecord]
  ) {
    let lists = try await withThrowingTaskGroup(of: (Int, [OuraRecord]?).self) { group in
      for (i, kind) in OuraDocuments.dateKinds.enumerated() {
        group.addTask { (i, try await OuraAPI.unlessNotReadable(kind) { try await api.days(kind, from, to) }) }
      }
      var out = [[OuraRecord]?](repeating: nil, count: OuraDocuments.dateKinds.count)
      for try await (i, list) in group { out[i] = list }
      return out
    }
    let hrFrom = FoodDay.start(of: from, rolloverHours: 0)
    let hrTo = min(now, FoodDay.start(of: FoodDay.addDays(to, 1), rolloverHours: 0))
    async let heart = OuraAPI.unlessNotReadable("heartrate") {
      try await api.list(
        "heartrate", ["start_datetime": isoString(ms: epochMs(hrFrom)), "end_datetime": isoString(ms: epochMs(hrTo))])
    }
    async let rings = OuraAPI.unlessNotReadable("ring_configuration") { try await api.list("ring_configuration", [:]) }
    async let personal = OuraAPI.unlessNotReadable("personal_info") {
      try JSONDecoder().decode(OuraRecord.self, from: try await api.get("personal_info"))
    }
    let (hr, ringList, me) = try await (heart, rings, personal)
    let readable = lists.filter { $0 != nil }.count + (hr == nil ? 0 : 1)
    let dated =
      zip(OuraDocuments.dateKinds, lists).flatMap { OuraDocuments.documents($0, $1 ?? []) }
      + OuraDocuments.heartrateDays(hr ?? [])
    var extra = OuraDocuments.documents("ring_configuration", ringList ?? [])
    if var me {
      me["id"] = .string("personal_info")
      extra += OuraDocuments.documents("personal_info", [me])
    }
    try database.storeOuraDocuments(dated + extra, now: now)
    return (dated.count, readable, ringList ?? [])
  }
}
