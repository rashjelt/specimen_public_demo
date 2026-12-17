// The phone's side of saving Apple Watch data (docs/apple-health-plan.md
// step 3): the rows HealthCore's WatchImport builds are saved on the
// phone. Apple Health itself is the queue: each type's anchor (where the
// last import stopped) is stored only after its rows are saved, so a pass
// cut short (the phone locked) fetches the same samples again next time,
// and the upserts on the Apple Health id make that harmless. Nothing here
// imports HealthKit.
import Foundation
import GRDB
import HealthCore

/// The newest Watch sample Specimen saved: when, and the Watch's hardware model.
public struct WatchLatest: Codable, Sendable, Equatable {
  public let at: Date
  public let hardware: String?

  public init(at: Date, hardware: String?) {
    self.at = at
    self.hardware = hardware
  }
}

extension LocalDatabase {
  // MARK: - Where the import stands (phone only, in local_meta)

  /// The first import's start: 180 days before it ran, kept so every later
  /// anchored query asks with the same predicate.
  public func watchImportFrom(now: Date = Date()) throws -> Date {
    try writer.write { db in
      if let text = try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'watch_from'"),
        let at = Timestamp.parse(text)
      {
        return at
      }
      let from = now.addingTimeInterval(-Double(WatchImport.firstDays) * 86_400)
      try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('watch_from', ?)", arguments: [Stored.iso(from)])
      return from
    }
  }

  /// A type's anchor (HKQueryAnchor, archived), nil before its first import.
  public func watchAnchor(_ type: String) throws -> Data? {
    try writer.read { db in
      try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: ["watch_anchor:\(type)"])
        .flatMap { Data(base64Encoded: $0) }
    }
  }

  public func setWatchAnchor(_ type: String, _ anchor: Data) throws {
    try writer.write { db in
      try db.execute(
        sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
        arguments: ["watch_anchor:\(type)", anchor.base64EncodedString()])
    }
  }

  public func watchLatest() throws -> WatchLatest? {
    try writer.read { db in
      try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'watch_latest'")
        .flatMap { try? Self.metaDecoder.decode(WatchLatest.self, from: Data($0.utf8)) }
    }
  }

  /// Keeps the newer of the stored and the given one.
  public func noteWatchLatest(_ latest: WatchLatest) throws {
    let text = String(decoding: try Self.metaEncoder.encode(latest), as: UTF8.self)
    try writer.write { db in
      let old = try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'watch_latest'")
        .flatMap { try? Self.metaDecoder.decode(WatchLatest.self, from: Data($0.utf8)) }
      if let old, !(old.at < latest.at) { return }
      try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('watch_latest', ?)", arguments: [text])
    }
  }

  private static let metaEncoder: JSONEncoder = {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .millisecondsSince1970
    return e
  }()
  private static let metaDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .millisecondsSince1970
    return d
  }()

  // MARK: - Deletions and the save

  /// Of the ids Apple Health says were deleted, the ones the app saved
  /// (Oura's and the iPhone's deletions come too and are none of its own).
  public func watchSavedIds(among ids: [String]) throws -> Set<String> {
    let lower = Set(ids.map { $0.lowercased() })
    if lower.isEmpty { return [] }
    return try writer.read { db in
      var out = Set<String>()
      for table in ["workouts", "runs", "watch_readings"] {
        let sql = table == "watch_readings" ? "SELECT id FROM watch_readings" : "SELECT id FROM \(table) WHERE source = 'apple_health'"
        for id in try String.fetchAll(db, sql: sql) where lower.contains(id.lowercased()) { out.insert(id) }
      }
      return out
    }
  }

  /// The import: an upsert on the id (lowercased, as the server kept a
  /// uuid; a re-import keeps the row's created_at), then the deletions.
  /// Step 1 of docs/local-first-plan.md checked it against the server's save.
  public func storeWatch(workouts: [WatchWorkoutRow], readings: [WatchReadingRow], deleted: Set<String>, now: Date = Date())
    throws
  {
    let userId = userId
    let stamp = Stored.iso(now)
    try writer.write { db in
      for w in workouts {
        var columns: [(String, DatabaseValueConvertible?)] = [
          ("id", w.id.lowercased()), ("user_id", userId), ("source", "apple_health"), ("started_at", w.startedAt),
          ("ended_at", w.endedAt), ("duration_s", w.durationS), ("active_kcal", w.activeKcal), ("avg_hr", w.avgHr),
          ("max_hr", w.maxHr), ("distance_m", w.distanceM),
        ]
        if w.table == .workouts { columns += [("kind", w.kind), ("activity", w.activity)] }
        try Self.upsertImported(db, w.table.rawValue, columns, stamp: stamp)
      }
      for r in readings {
        try Self.upsertImported(
          db, "watch_readings",
          [
            ("id", r.id.lowercased()), ("user_id", userId), ("kind", r.kind.rawValue), ("measured_at", r.measuredAt),
            ("ended_at", r.endedAt), ("value", r.value), ("device", r.device),
          ], stamp: stamp)
      }
      let gone = deleted.map { $0.lowercased() }
      if !gone.isEmpty {
        for table in ["workouts", "runs", "watch_readings"] {
          try db.execute(
            sql: "DELETE FROM \(table) WHERE id IN (\(gone.map { _ in "?" }.joined(separator: ", ")))",
            arguments: StatementArguments(gone))
        }
      }
    }
  }

  /// One imported row: new with created_at now, or its columns replaced.
  private static func upsertImported(_ db: Database, _ table: String, _ columns: [(String, DatabaseValueConvertible?)], stamp: String)
    throws
  {
    let all = columns + [("created_at", stamp), ("updated_at", stamp), ("change_xid", Int64(0))]
    let updates = (columns.dropFirst().map(\.0) + ["updated_at"]).map { "\($0) = excluded.\($0)" }.joined(separator: ", ")
    try db.execute(
      sql: """
        INSERT INTO \(table) (\(all.map(\.0).joined(separator: ", "))) VALUES (\(all.map { _ in "?" }.joined(separator: ", ")))
        ON CONFLICT (id) DO UPDATE SET \(updates)
        """, arguments: StatementArguments(all.map(\.1)))
  }
}

