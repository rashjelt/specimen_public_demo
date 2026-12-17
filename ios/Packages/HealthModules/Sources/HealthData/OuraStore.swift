// Oura on the phone's database (local-first plan step 5): the phone's own
// connection row (when it last fetched, its last error, how far the history
// walk got), Oura's rows read into `OuraMap.Tables` and written back after
// `OuraMap.sync`, and every record kept as sent in `oura_documents`.
import Foundation
import GRDB
import HealthCore

/// The phone's Oura state: nil when Oura isn't connected.
public struct OuraState: Sendable, Equatable {
  public let lastFetchAt: Date?
  /// The first long fetch (120 days) has run.
  public let backfilled: Bool
  /// The earliest day kept by the history walk, and when it reached the start.
  public let historyFrom: String?
  public let historyDone: Bool
}

extension LocalDatabase {
  // MARK: The connection row

  public func ouraState() throws -> OuraState? {
    try writer.read { db in try Self.ouraState(db) }
  }

  static func ouraState(_ db: Database) throws -> OuraState? {
    try Row.fetchOne(db, sql: "SELECT * FROM oura_connection LIMIT 1").map { r in
      OuraState(
        lastFetchAt: try ouraFetchedAt(db) ?? Stored.date(r["last_sync_at"]),
        backfilled: (r["activity_backfill_at"] as String?) != nil, historyFrom: r["history_from"],
        historyDone: (r["history_done_at"] as String?) != nil)
    }
  }

  /// The last fetch's time, in local_meta: written every minute while the
  /// app is open, so no screen is re-read for it (the row's `last_sync_at`
  /// is the server's last sync before step 5).
  static func ouraFetchedAt(_ db: Database) throws -> Date? {
    Stored.date(try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'oura_fetched_at'"))
  }

  /// Oura connected (Connect, or the server says so): the row, if the
  /// phone has none; an existing one keeps its progress, its error cleared.
  public func ouraConnected(now: Date = Date()) throws {
    let stamp = Stored.iso(now)
    let userId = userId
    try writer.write { db in
      if try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM oura_connection") == 0 {
        try db.execute(
          sql: "INSERT INTO oura_connection (user_id, connected_at, updated_at, change_xid) VALUES (?, ?, ?, 0)",
          arguments: [userId, stamp, stamp])
      } else {
        try db.execute(sql: "UPDATE oura_connection SET last_error = NULL, updated_at = ?", arguments: [stamp])
      }
    }
  }

  /// Disconnected (here or on the server): the row goes; Oura's days stay.
  public func ouraDisconnected() throws {
    try writer.write { db in try db.execute(sql: "DELETE FROM oura_connection") }
  }

  /// A fetch finished: its time, the error cleared and the first long
  /// fetch noted, each written only when it changes a row.
  func noteOuraFetch(now: Date) throws {
    let stamp = Stored.iso(now)
    try writer.write { db in
      try db.execute(
        sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('oura_fetched_at', ?)", arguments: [stamp])
      try db.execute(sql: "UPDATE oura_connection SET last_error = NULL, updated_at = ? WHERE last_error IS NOT NULL", arguments: [stamp])
      try db.execute(
        sql: "UPDATE oura_connection SET activity_backfill_at = ?, updated_at = ? WHERE activity_backfill_at IS NULL",
        arguments: [stamp, stamp])
    }
  }

  /// Why a fetch didn't finish, shown in Settings → Oura.
  func noteOuraError(_ message: String, now: Date) throws {
    try writer.write { db in
      try db.execute(
        sql: "UPDATE oura_connection SET last_error = ?, updated_at = ? WHERE last_error IS NOT ?",
        arguments: [message, Stored.iso(now), message])
    }
  }

  func noteOuraHistory(from: String, done: Bool, now: Date) throws {
    let stamp = Stored.iso(now)
    try writer.write { db in
      try db.execute(
        sql: "UPDATE oura_connection SET history_from = ?, history_done_at = ?, updated_at = ?",
        arguments: [from, done ? stamp : nil, stamp])
    }
  }

  /// The history walk is done: from the first day any record was kept for.
  func noteOuraHistoryDone(now: Date) throws {
    let stamp = Stored.iso(now)
    try writer.write { db in
      let first = try String.fetchOne(db, sql: "SELECT min(day) FROM oura_documents WHERE day IS NOT NULL")
      try db.execute(
        sql: "UPDATE oura_connection SET history_from = coalesce(?, history_from), history_done_at = ?, updated_at = ?",
        arguments: [first, stamp, stamp])
    }
  }

  // MARK: Oura's rows

  /// What `OuraMap.sync` needs of a fetch from `start`: the days from the
  /// day before, Oura's runs and workouts from two days before (all a
  /// fetch can match, change or remove).
  func ouraTables(start: String) throws -> OuraMap.Tables {
    let from = FoodDay.addDays(start, -1)
    let since = Stored.iso(FoodDay.start(of: FoodDay.addDays(start, -2), rolloverHours: 0))
    return try writer.read { db in
      let days = try Row.fetchAll(
        db, sql: "SELECT day, \(OuraMap.dayFields.joined(separator: ", ")) FROM oura_daily WHERE day >= ?", arguments: [from])
      func workouts(_ table: String) throws -> [OuraRecord] {
        try Row.fetchAll(
          db, sql: "SELECT * FROM \(table) WHERE source = 'oura' AND julianday(started_at) >= julianday(?)", arguments: [since]
        ).map { Self.record($0, table: table, skip: ["user_id", "created_at", "updated_at", "change_xid"]) }
      }
      return OuraMap.Tables(
        days: days.map { Self.record($0, table: "oura_daily", skip: []) }, runs: try workouts("runs"),
        workouts: try workouts("workouts"))
    }
  }

  /// Writes what `OuraMap.sync` changed: each new or changed day by its
  /// columns (others kept), Oura's runs and workouts added, changed by id
  /// or removed. One transaction.
  func storeOura(before: OuraMap.Tables, after: OuraMap.Tables, now: Date) throws {
    let userId = userId
    let stamp = Stored.iso(now)
    try writer.write { db in
      let oldDays = Dictionary(before.days.compactMap { r in r["day"]?.string.map { ($0, r) } }) { a, _ in a }
      for row in after.days {
        guard let day = row["day"]?.string, oldDays[day] != row else { continue }
        let columns = row.keys.filter { $0 != "day" }.sorted()
        let names = ["user_id", "day"] + columns + ["updated_at", "change_xid"]
        let values: [DatabaseValue] =
          [userId.databaseValue, day.databaseValue] + columns.map { Self.value(row[$0]!, table: "oura_daily", column: $0) }
          + [stamp.databaseValue, 0.databaseValue]
        try db.execute(
          sql: """
            INSERT INTO oura_daily (\(names.joined(separator: ", "))) VALUES (\(names.map { _ in "?" }.joined(separator: ", ")))
            ON CONFLICT (user_id, day) DO UPDATE SET \((columns + ["updated_at"]).map { "\($0) = excluded.\($0)" }.joined(separator: ", "))
            """, arguments: StatementArguments(values))
      }
      for (table, old, new) in [("runs", before.runs, after.runs), ("workouts", before.workouts, after.workouts)] {
        let oldById = Dictionary(old.compactMap { r in r["id"]?.string.map { ($0, r) } }) { a, _ in a }
        let kept = Set(new.compactMap { $0["id"]?.string })
        for id in oldById.keys where !kept.contains(id) {
          try db.execute(sql: "DELETE FROM \(table) WHERE id = ?", arguments: [id])
        }
        for row in new {
          let columns = row.keys.filter { $0 != "id" && $0 != "source" }.sorted()
          let values = columns.map { Self.value(row[$0]!, table: table, column: $0) }
          if let id = row["id"]?.string {
            guard oldById[id] != row else { continue }
            try db.execute(
              sql: "UPDATE \(table) SET \((columns + ["updated_at"]).map { "\($0) = ?" }.joined(separator: ", ")) WHERE id = ?",
              arguments: StatementArguments(values + [stamp.databaseValue, id.databaseValue]))
          } else {
            let names = ["id", "user_id", "source"] + columns + ["created_at", "updated_at", "change_xid"]
            try db.execute(
              sql: "INSERT INTO \(table) (\(names.joined(separator: ", "))) VALUES (\(names.map { _ in "?" }.joined(separator: ", ")))",
              arguments: StatementArguments(
                [UUID().uuidString.lowercased().databaseValue, userId.databaseValue, "oura".databaseValue] + values
                  + [stamp.databaseValue, stamp.databaseValue, 0.databaseValue]))
          }
        }
      }
    }
  }

  // MARK: Every record as sent

  /// Upserted on (kind, Oura's id): a record Oura changed replaces the old one.
  func storeOuraDocuments(_ documents: [OuraDocuments.Document], now: Date) throws {
    guard !documents.isEmpty else { return }
    let userId = userId
    let stamp = Stored.iso(now)
    try writer.write { db in
      let upsert = try db.cachedStatement(
        sql: """
          INSERT INTO oura_documents (user_id, kind, oura_id, day, start_at, end_at, data, synced_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT (kind, oura_id) DO UPDATE SET day = excluded.day, start_at = excluded.start_at,
            end_at = excluded.end_at, data = excluded.data, synced_at = excluded.synced_at
          -- An unchanged document isn't rewritten: no write, so no cloud backup for it.
          WHERE oura_documents.data IS NOT excluded.data OR oura_documents.day IS NOT excluded.day
            OR oura_documents.start_at IS NOT excluded.start_at OR oura_documents.end_at IS NOT excluded.end_at
          """)
      for d in documents {
        try upsert.execute(arguments: [
          userId, d.kind, d.ouraId, d.day, d.startAt, d.endAt, OuraJSON.object(d.data).jsonText, stamp,
        ])
      }
    }
  }

  /// When every kind of record was last fetched (nil: never on this phone).
  func ouraDocumentsAt() throws -> Date? {
    try writer.read { db in
      Stored.date(try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'oura_documents_at'"))
    }
  }

  func noteOuraDocuments(now: Date) throws {
    try writer.write { db in
      try db.execute(
        sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES ('oura_documents_at', ?)", arguments: [Stored.iso(now)])
    }
  }

  // MARK: Values

  /// A row's columns as Oura's JSON values (numbers as numbers, the rest as text).
  static func record(_ row: Row, table: String, skip: Set<String>) -> OuraRecord {
    var out: OuraRecord = [:]
    for name in row.columnNames where !skip.contains(name) {
      let v: DatabaseValue = row[name]
      switch v.storage {
      case .null: out[name] = .null
      case .int64(let i): out[name] = .number(Double(i))
      case .double(let d): out[name] = .number(d)
      case .string(let s): out[name] = MirrorSchema.table(table)?.column(name)?.kind == .json ? Self.parse(s) : .string(s)
      case .blob: out[name] = .null
      }
    }
    return out
  }

  static func parse(_ text: String) -> OuraJSON {
    (try? JSONDecoder().decode(OuraJSON.self, from: Data(text.utf8))) ?? .null
  }

  /// A value for its column: JSON as text, numbers as Oura sent them (a
  /// whole number as an integer).
  static func value(_ v: OuraJSON, table: String, column: String) -> DatabaseValue {
    switch v {
    case .null: return .null
    case .bool(let b): return b.databaseValue
    case .string(let s): return s.databaseValue
    case .number(let x):
      if MirrorSchema.table(table)?.column(column)?.kind == .integer, x.rounded() == x, abs(x) < 1e15 {
        return Int64(x).databaseValue
      }
      return x.databaseValue
    case .array, .object: return v.jsonText.databaseValue
    }
  }
}
