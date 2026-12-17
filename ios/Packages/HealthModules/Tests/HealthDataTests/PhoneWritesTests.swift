import Foundation
import GRDB
import Testing

@testable import HealthCore
@testable import HealthData

/// Each save kind as step 1 of docs/local-first-plan.md left it: step 1
/// showed every save on the phone ends with the rows the server ends with,
/// and `PhoneWritesGolden` holds those rows, recorded before the switch
/// (step 3) moved the server's triggers and checks into the phone's
/// database. Each case's seed and save run on a fresh phone database; every
/// row the save changed is written out with ids as their case names,
/// times and days as their rank in the case, and must match the recording.
///   PHONE_WRITES_WRITE=<path to PhoneWritesGolden.swift> swift test --filter PhoneWrites
/// records it again (only for a deliberate change).
@Suite(.serialized) struct PhoneWritesTests {
  @Test(arguments: matchCases.map(\.name)) func savesWhatStepOneSaved(_ name: String) throws {
    let c = try #require(matchCases.first { $0.name == name })
    let got = try PhoneWrites.run(c)
    if PhoneWrites.recording {
      PhoneWrites.recorded.set(name, got)
      return
    }
    let want = try #require(phoneWritesGolden[name], "no recording for \(name)")
    #expect(got == want, "\(name) changed:\n\(got)\n--- recorded ---\n\(want)")
  }

  /// The failure of 2026-12-17: a seed at 12:00:04.999 and its save at
  /// 12:00:05.001 are one moment (the old 10 s windows split them at :05);
  /// times 10 s apart are still two.
  @Test func timesAcrossAWindowEdgeShareARank() throws {
    let ms = { (s: String) in try #require(Normalizer.bucket(s)) }
    let seed = try ms("2026-12-17T12:00:04.999Z")
    let save = try ms("2026-12-17T12:00:05.001Z")
    let later = try ms("2026-12-17T12:00:15.001Z")
    #expect(save - seed == 2)
    #expect(Normalizer.ranks([seed, save, later]) == [seed: 1, save: 1, later: 2])
  }

  /// Runs last (by name): writes the recording when asked to.
  @Test func zzWriteRecording() throws {
    guard PhoneWrites.recording, let path = ProcessInfo.processInfo.environment["PHONE_WRITES_WRITE"] else { return }
    let all = PhoneWrites.recorded.all()
    var out = "// Recorded by PhoneWritesTests (PHONE_WRITES_WRITE) before the step 3 switch; never edited by hand.\n"
    out += "let phoneWritesGolden: [String: String] = [\n"
    for (name, text) in all.sorted(by: { $0.key < $1.key }) {
      out += "  \(PhoneWrites.literal(name)): #\"\"\"\n\(text)\n\"\"\"#,\n"
    }
    out += "]\n"
    try out.write(toFile: path, atomically: true, encoding: .utf8)
  }
}

enum PhoneWrites {
  static let user = "11111111-1111-4111-8111-111111111111"
  static var recording: Bool { ProcessInfo.processInfo.environment["PHONE_WRITES_WRITE"] != nil }

  final class Store: @unchecked Sendable {
    private var values: [String: String] = [:]
    private let lock = NSLock()
    func set(_ k: String, _ v: String) { lock.withLock { values[k] = v } }
    func all() -> [String: String] { lock.withLock { values } }
  }
  static let recorded = Store()

  static func literal(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  static func run(_ c: MatchCase) throws -> String {
    let phone = try LocalDatabase(userId: user, writer: DatabaseQueue())
    // A phone that has all its data (before the switch: downloaded).
    try phone.writer.write {
      try $0.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('downloaded_at', '2026-11-22T00:00:00.000Z')")
    }
    var ids = Ids()
    try c.seed(phone, &ids)
    let before = try Rows.of(phone)
    try c.save(phone, ids)
    let after = try Rows.of(phone)
    let touched = Rows.changed(before, after)
    var n = Normalizer(names: [user: "<user>"])
    for (k, v) in ids where v.count == 36 { n.names[v.lowercased()] = "<\(k)>" }
    // Ranks over every time and day in the touched rows, before and after.
    var times = Set<Int>()
    var days = Set<String>()
    for ref in touched {
      for row in [before[ref], after[ref]].compactMap({ $0 }) {
        for (_, v) in row { n.collect(v, times: &times, days: &days) }
      }
    }
    n.timeRank = Normalizer.ranks(times)
    n.dayRank = Dictionary(uniqueKeysWithValues: days.sorted().enumerated().map { ($1, $0 + 1) })
    let lines = touched.map { ref -> String in
      let show = { (row: [String: DatabaseValue]?) -> String in
        guard let row else { return "-" }
        let table = MirrorSchema.table(ref.table)!
        return table.columns.filter { !Rows.stamps.contains($0.name) }.map { c in
          "\(c.name)=\(n.render(row[c.name] ?? .null, kind: c.kind))"
        }.joined(separator: " ")
      }
      return "\(ref.table): \(show(before[ref])) => \(show(after[ref]))"
    }
    return lines.sorted().joined(separator: "\n")
  }
}

/// Ids by their case names, other uuids as <uuid>, times and days by rank
/// (the cases run on the real clock, so only order and equality are stable;
/// times a few seconds apart count as one, the save's own moments).
struct Normalizer {
  var names: [String: String]
  var timeRank: [Int: Int] = [:]
  var dayRank: [String: Int] = [:]

  nonisolated(unsafe) static let uuid = try! Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")
  nonisolated(unsafe) static let day = try! Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
  /// A photo file's name: its time and a random part.
  nonisolated(unsafe) static let photoName = try! Regex("[0-9]{8}T[0-9]{6}Z-[a-z0-9]+")

  /// A time's milliseconds, nil for any other text.
  static func bucket(_ s: String) -> Int? {
    guard s.count > 10, s.contains("T") || s.contains(" "), s.first?.isNumber == true, let d = Timestamp.parse(s) else { return nil }
    return Int((d.timeIntervalSince1970 * 1000).rounded())
  }

  /// Times closer than this to the one before them are one moment. A seed
  /// and its save are milliseconds apart and the cases' own offsets are a
  /// minute or more, so nothing sits near it (but a case using today's
  /// 04:00, run in the 5 s after 04:00; the old windows had that too).
  static let sameMomentMs = 5_000

  /// Each time's rank, times of one moment sharing it. Grouped by the gap
  /// to the time before, not by fixed 10 s windows: a seed and a save on
  /// either side of a window's edge got two ranks, and the case failed
  /// about once in thousands of runs (2026-12-17).
  static func ranks(_ times: Set<Int>) -> [Int: Int] {
    var out: [Int: Int] = [:]
    var rank = 0
    var last: Int?
    for t in times.sorted() {
      if last.map({ t - $0 >= sameMomentMs }) ?? true { rank += 1 }
      out[t] = rank
      last = t
    }
    return out
  }

  func collect(_ v: DatabaseValue, times: inout Set<Int>, days: inout Set<String>) {
    guard let s = String.fromDatabaseValue(v) else { return }
    collectText(s, times: &times, days: &days)
    if s.first == "{" || s.first == "[", let j = try? JSONSerialization.jsonObject(with: Data(s.utf8)) { collectJSON(j, &times, &days) }
  }

  private func collectText(_ s: String, times: inout Set<Int>, days: inout Set<String>) {
    if let b = Self.bucket(s) { times.insert(b) } else if s.wholeMatch(of: Self.day) != nil { days.insert(s) }
  }

  private func collectJSON(_ j: Any, _ times: inout Set<Int>, _ days: inout Set<String>) {
    switch j {
    case let d as [String: Any]: for (_, v) in d { collectJSON(v, &times, &days) }
    case let a as [Any]: for v in a { collectJSON(v, &times, &days) }
    case let s as String: collectText(s, times: &times, days: &days)
    default: break
    }
  }

  func text(_ s: String) -> String {
    if let b = Self.bucket(s), let r = timeRank[b] { return "<t\(r)>" }
    if s.wholeMatch(of: Self.day) != nil, let r = dayRank[s] { return "<d\(r)>" }
    return s.replacing(Self.uuid) { m in names[String(s[m.range]).lowercased()] ?? "<uuid>" }
      .replacing(Self.photoName) { _ in "<photo>" }
  }

  func json(_ j: Any) -> Any {
    switch j {
    case let d as [String: Any]:
      return Dictionary(uniqueKeysWithValues: d.filter { !Rows.stamps.contains($0.key) }.map { ($0.key, json($0.value)) })
    case let a as [Any]: return a.map(json)
    case let s as String: return text(s)
    default: return j
    }
  }

  func render(_ v: DatabaseValue, kind: MirrorKind) -> String {
    if v.isNull { return "null" }
    switch kind {
    case .integer, .boolean, .real:
      let d = Double.fromDatabaseValue(v) ?? .nan
      return d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : String(d)
    case .json:
      guard let s = String.fromDatabaseValue(v),
        let j = try? JSONSerialization.jsonObject(with: Data(s.utf8), options: .fragmentsAllowed),
        let data = try? JSONSerialization.data(withJSONObject: json(j), options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
      else { return "?" }
      return String(decoding: data, as: UTF8.self)
    case .text:
      guard let s = String.fromDatabaseValue(v) else { return "?" }
      // A text column holding JSON (the history rows' data).
      if s.first == "{", let j = try? JSONSerialization.jsonObject(with: Data(s.utf8)),
        let data = try? JSONSerialization.data(withJSONObject: json(j), options: [.sortedKeys, .withoutEscapingSlashes])
      {
        return String(decoding: data, as: UTF8.self)
      }
      return text(s)
    }
  }
}
