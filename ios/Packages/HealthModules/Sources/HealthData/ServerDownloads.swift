// What the phone takes from the server once: the label history (local-first
// step 3, until step 6 drops the server's tables) and, since step 5, the
// server's archive of every Oura record (`oura_documents`, megabytes of it), resumed
// where it stopped. Everything else is the phone's own.
import Foundation
import GRDB
import HealthCore

public struct DownloadError: Error, CustomStringConvertible {
  public let description: String
}

/// Where the archive's pages come from (SupabaseRemote; a fake in tests).
public protocol OuraArchiveSource: Sendable {
  /// Records after (kind, Oura id) in that order, with how many are left when asked.
  func ouraDocuments(after: OuraArchiveCursor?, limit: Int, count: Bool) async throws -> (data: Data, left: Int?)
}

public struct OuraArchiveCursor: Sendable, Equatable, Codable {
  public let kind: String
  public let ouraId: String
}

public enum ServerDownloads {
  /// Rows per request; Supabase's API answers at most 1 000 by default.
  static let pageSize = 1000

  /// All of a table's rows, page by page in primary-key order, until the
  /// exact count from the first page is reached, then checked against it.
  static func fetchAll(_ table: MirrorTable, remote: SupabaseRemote) async throws -> [[DatabaseValue]] {
    var all: [[DatabaseValue]] = []
    var total: Int?
    while true {
      let (data, count) = try await remote.page(table, from: all.count, to: all.count + pageSize - 1, count: total == nil)
      if total == nil { total = count }
      let page = try MirrorRows.decode(data, table: table)
      all += page
      if page.isEmpty || (total.map { all.count >= $0 } ?? false) { break }
    }
    if let total, total != all.count {
      throw DownloadError(description: "\(table.name): got \(all.count) rows, the server has \(total). Try again.")
    }
    return all
  }

  /// Rows into their tables as they are (the demo's Oura rows).
  static func insert(_ all: [String: [[DatabaseValue]]], into db: Database) throws {
    for (name, rows) in all {
      guard let table = MirrorSchema.table(name) else { continue }
      let insert = try db.cachedStatement(sql: table.upsertSQL)
      for row in rows { try insert.execute(arguments: StatementArguments(row)) }
    }
  }

  // MARK: - The label history, once (step 3)

  static let historyTables = ["foods_history", "intake_products_history"]
  static let historyKey = "history_downloaded"

  /// The server's earlier label versions, added to the ones the phone has
  /// made since the update; once, retried on each open until it's done.
  public static func history(remote: SupabaseRemote, into database: LocalDatabase) async throws {
    guard try await database.writer.read({ try String.fetchOne($0, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [historyKey]) }) == nil
    else { return }
    var fetched: [(MirrorTable, [[DatabaseValue]])] = []
    for name in historyTables {
      guard let table = MirrorSchema.table(name) else { continue }
      fetched.append((table, try await fetchAll(table, remote: remote)))
    }
    try await keepHistory(fetched, into: database)
  }

  /// The insert step of `history`, apart from the fetch so a test can run
  /// it. Each row under the phone's owner id, as `ouraArchive` does: the
  /// owner is read from the first table with a row (`rowsOwner`), which can
  /// be a history table.
  static func keepHistory(_ fetched: [(MirrorTable, [[DatabaseValue]])], into database: LocalDatabase) async throws {
    let userId = database.userId
    try await database.writer.write { db in
      for (table, rows) in fetched {
        let insert = try db.cachedStatement(sql: table.insertSQL.replacingOccurrences(of: "INSERT", with: "INSERT OR IGNORE"))
        let owner = table.columns.firstIndex { $0.name == "user_id" }
        for var row in rows {
          if let owner { row[owner] = userId.databaseValue }
          try insert.execute(arguments: StatementArguments(row))
        }
      }
      try db.execute(
        sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)", arguments: [historyKey, Stored.iso(Date())])
    }
  }

  // MARK: - Oura's archive, once (step 5)

  static let archiveDoneKey = "oura_archive_done"
  static let archiveAfterKey = "oura_archive_after"
  static let archiveCountKey = "oura_archive_count"
  /// Records per request: a night's record with its series is tens of kB.
  public static let archivePage = 200

  /// The server's records added to the phone's (a record the phone already
  /// fetched itself is newer and stays), page by page in key order, each
  /// page with where it got to, so a stopped download goes on from there.
  /// Nil once done (or done before); else how far it got and why it stopped.
  public static func ouraArchive(
    from source: some OuraArchiveSource, into database: LocalDatabase, pageSize: Int = archivePage,
    progress: @Sendable (PhotoDownload) -> Void = { _ in }
  ) async -> PhotoDownload? {
    let table = MirrorSchema.table("oura_documents")!
    let userId = database.userId
    var total: Int?
    var done = 0
    do {
      let (finished, after, count) = try await database.writer.read { db in
        func meta(_ key: String) throws -> String? {
          try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key])
        }
        return (try meta(archiveDoneKey) != nil, try meta(archiveAfterKey), try meta(archiveCountKey).flatMap { Int($0) })
      }
      if finished { return nil }
      done = count ?? 0
      var cursor = after.flatMap { try? JSONDecoder().decode(OuraArchiveCursor.self, from: Data($0.utf8)) }
      while true {
        let (data, left) = try await source.ouraDocuments(after: cursor, limit: pageSize, count: total == nil)
        if total == nil { total = (left ?? 0) + done }
        let rows = try MirrorRows.decode(data, table: table)
        let last = rows.last.map {
          OuraArchiveCursor(kind: String.fromDatabaseValue($0[1]) ?? "", ouraId: String.fromDatabaseValue($0[2]) ?? "")
        }
        let next = done + rows.count
        let finishedNow = rows.count < pageSize
        try await database.writer.write { db in
          let insert = try db.cachedStatement(sql: table.insertSQL.replacingOccurrences(of: "INSERT", with: "INSERT OR IGNORE"))
          for var row in rows {
            row[0] = userId.databaseValue  // the phone's rows carry its own owner id
            try insert.execute(arguments: StatementArguments(row))
          }
          var notes: [(String, String)] = [(archiveCountKey, String(next))]
          if let last, let text = try? JSONEncoder().encode(last) { notes.append((archiveAfterKey, String(decoding: text, as: UTF8.self))) }
          if finishedNow { notes.append((archiveDoneKey, Stored.iso(Date()))) }
          for (key, value) in notes {
            try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, value])
          }
        }
        done = next
        total = max(total ?? 0, done)
        if finishedNow { return nil }
        progress(PhotoDownload(done: done, total: total!))
        cursor = last
      }
    } catch {
      let reason: BackupStatus.Reason = error is URLError ? .offline : .server
      return PhotoDownload(done: done, total: max(total ?? done, done), failed: reason)
    }
  }
}
