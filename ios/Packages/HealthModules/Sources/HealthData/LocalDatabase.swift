// The phone's copy of the user's data: one SQLite file per user
// (docs/architecture.md "The local database and sync").
import Foundation
import GRDB

public final class LocalDatabase: Sendable {
  public let userId: String
  public let writer: any DatabaseWriter

  /// Opens (or creates) the user's database file and brings its schema up
  /// to date. The folder uses iOS data protection: encrypted while the
  /// phone is locked, readable after the first unlock (so a later
  /// background sync can run).
  ///
  /// `userId` is the id a new database's rows get (the account's, or a new
  /// one without an account); a database that has one keeps its own
  /// (`owner`), so signing in, out or restoring never rewrites rows.
  public convenience init(userId: String) throws {
    let folder = try Self.folder(for: userId, create: true)
    var config = Configuration()
    config.label = "HealthData.LocalDatabase"
    let pool = try DatabasePool(path: folder.appendingPathComponent(Self.fileName).path, configuration: config)
    try Self.migrate(pool, copies: folder.appendingPathComponent(Self.copiesName, isDirectory: true))
    try self.init(userId: try Self.owner(pool, proposed: userId), writer: pool)
    try Self.protect(folder)
  }

  static let fileName = "health.sqlite"

  // MARK: - Whose rows (local-first plan step 4: the account is optional)

  /// The user id this database's rows carry, kept in `local_meta`: the
  /// first time, the id its rows already have (a database from before step
  /// 4, or a restored one), else `proposed`.
  static func owner(_ writer: any DatabaseWriter, proposed: String) throws -> String {
    try writer.write { db in
      if let id = try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'owner'") { return id }
      let id = try rowsOwner(db) ?? proposed
      try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('owner', ?)", arguments: [id])
      return id
    }
  }

  /// Any row of the person's (signing in asks before a backup replaces it).
  public func hasData() throws -> Bool {
    try writer.read { try Self.rowsOwner($0) != nil }
  }

  /// The user id of any row (one user per phone).
  static func rowsOwner(_ db: Database) throws -> String? {
    let tables = try String.fetchAll(
      db,
      sql: """
        SELECT m.name FROM sqlite_master m
        WHERE m.type = 'table' AND EXISTS (SELECT 1 FROM pragma_table_info(m.name) WHERE name = 'user_id')
        ORDER BY m.name
        """)
    for table in tables {
      if let id = try String.fetchOne(db, sql: "SELECT user_id FROM \"\(table)\" WHERE user_id IS NOT NULL LIMIT 1") { return id }
    }
    return nil
  }

  /// For tests: any GRDB writer, e.g. an in-memory DatabaseQueue. `copies`:
  /// where a copy goes before a database change (none for a test's or the
  /// demo's database).
  public init(userId: String, writer: any DatabaseWriter, copies: URL? = nil) throws {
    self.userId = userId
    self.writer = writer
    try Self.migrate(writer, copies: copies)
    writer.add(transactionObserver: changes, extent: .databaseLifetime)
  }

  /// Every commit since the database opened (the cloud backup's change signal).
  public let changes = DatabaseChanges()

  // MARK: - Pre-change copies (local-first plan step 2)

  static let copiesName = "Pre-change copies"
  /// How many copies are kept, the newest.
  static let copiesKept = 3

  /// Brings the schema up to date, first copying a database that has data
  /// and a change to run (SQLite's backup), so a change that goes wrong
  /// loses nothing.
  static func migrate(_ writer: any DatabaseWriter, copies: URL?, migrator: DatabaseMigrator = migrator, now: Date = Date()) throws {
    if let copies {
      let changes = try writer.read { db in
        try !migrator.appliedIdentifiers(db).isEmpty && !migrator.hasCompletedMigrations(db)
      }
      if changes { try copyBeforeChange(writer, into: copies, now: now) }
    }
    do {
      try migrator.migrate(writer)
    } catch {
      // The change that failed rolled back: the data is as it was, and its
      // copy stays in Pre-change copies.
      throw ChangeFailed(reason: String(describing: error))
    }
  }

  /// A database change that didn't run (the app opens on its message).
  public struct ChangeFailed: Error, CustomStringConvertible {
    public let reason: String
    public var description: String { reason }
  }

  /// "2026-11-22 10.32.05.sqlite" (UTC, so names sort by time); the oldest
  /// past `copiesKept` go.
  static func copyBeforeChange(_ writer: any DatabaseWriter, into folder: URL, now: Date) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd HH.mm.ss"
    let file = folder.appendingPathComponent("\(f.string(from: now)).sqlite")
    try? fm.removeItem(at: file)
    let copy = try DatabaseQueue(path: file.path)
    try writer.backup(to: copy)
    try copy.close()
    let all = try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".sqlite") }.sorted()
    for old in all.dropLast(copiesKept) { try? fm.removeItem(at: folder.appendingPathComponent(old)) }
  }

  /// Closes the database (before the demo's folder is replaced).
  public func close() throws {
    if let pool = writer as? DatabasePool { try pool.close() }
    if let queue = writer as? DatabaseQueue { try queue.close() }
  }

  /// Deletes a database's folder: only the demo's (sign-out keeps the
  /// phone's data, step 3).
  public static func delete(userId: String) throws {
    let folder = try folder(for: userId, create: false)
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  // MARK: - Files

  /// The phone's data, whoever signs in (step 3: it no longer belongs to
  /// the account, and sign-out keeps it).
  static let phoneFolderName = "Phone"
  /// Any id but the demo's names the phone's folder (for the folder alone).
  static let phoneId = "00000000-0000-0000-0000-000000000000"

  /// Application Support/Phone/ (the demo's: Users/<demo id>/), excluded
  /// from iCloud backup (the app makes its own): the database, its photos,
  /// its pre-change copies and the backup status.
  static func folder(for userId: String, create: Bool) throws -> URL {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return try folder(for: userId, in: base, create: create)
  }

  static func folder(for userId: String, in base: URL, create: Bool) throws -> URL {
    let safe = userId.filter { $0.isHexDigit || $0 == "-" }
    precondition(!safe.isEmpty, "user id must be a uuid")
    let users = base.appendingPathComponent("Users", isDirectory: true)
    var folder =
      userId == Demo.userId
      ? users.appendingPathComponent(safe, isDirectory: true)
      : base.appendingPathComponent(phoneFolderName, isDirectory: true)
    if userId != Demo.userId { try moveOffAccount(userId: safe, users: users, to: folder) }
    if create {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: protection)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try folder.setResourceValues(values)
    }
    return folder
  }

  /// Before step 3 the data was in Users/<user id>/: one rename moves the
  /// folder, everything in it unchanged. Only when the phone's folder isn't
  /// there yet, so it never overwrites.
  static func moveOffAccount(userId: String, users: URL, to folder: URL) throws {
    let fm = FileManager.default
    let old = users.appendingPathComponent(userId, isDirectory: true)
    guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: folder.path) else { return }
    try fm.moveItem(at: old, to: folder)
  }

  #if os(iOS)
    private static var protection: [FileAttributeKey: Any] {
      [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
    }
  #else
    private static var protection: [FileAttributeKey: Any]? { nil }
  #endif

  /// New files inherit the folder's protection class; set it on the
  /// files SQLite has already made too (database, -wal, -shm).
  private static func protect(_ folder: URL) throws {
    #if os(iOS)
      let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      for file in files {
        try FileManager.default.setAttributes(protection, ofItemAtPath: file.path)
      }
    #endif
  }

  // MARK: - Schema

  /// Every table on the phone, as explicit migrations (step 1c): the
  /// phone's own `local_` tables and the mirror tables
  /// (Mirror/MirrorMigrations.swift). Registered migrations never change:
  /// the outbox's tables made here go in step 3's (PhoneRulesMigration).
  static var migrator: DatabaseMigrator {
    var m = DatabaseMigrator()
    m.registerMigration("1a local tables") { db in
      try db.execute(
        sql: """
          CREATE TABLE local_meta (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
          CREATE TABLE local_downloads (
            table_name TEXT PRIMARY KEY NOT NULL,
            row_count INTEGER NOT NULL,
            downloaded_at TEXT NOT NULL
          );
          """)
    }
    MirrorMigrations.register(in: &m)
    m.registerMigration("1c outbox") { db in
      try db.execute(
        sql: """
          -- Writes waiting for the server, in order (position), and the
          -- ones it refused (failed_at set), until tried again or discarded.
          CREATE TABLE local_outbox (
            id TEXT PRIMARY KEY NOT NULL,
            position INTEGER NOT NULL,
            kind TEXT NOT NULL,
            args TEXT NOT NULL,
            supersede_key TEXT,
            queued_at TEXT NOT NULL,
            failing_since TEXT,
            failed_at TEXT,
            error TEXT
          );
          CREATE INDEX local_outbox_position ON local_outbox (position);
          -- The mirror rows each write changed on the phone: a pull leaves
          -- them alone while any write holds them.
          CREATE TABLE local_outbox_rows (
            item_id TEXT NOT NULL REFERENCES local_outbox (id) ON DELETE CASCADE,
            table_name TEXT NOT NULL,
            row_key TEXT NOT NULL,
            PRIMARY KEY (item_id, table_name, row_key)
          );
          CREATE INDEX local_outbox_rows_key ON local_outbox_rows (table_name, row_key);
          -- The server's copy of each held row (row NULL: none on the
          -- server), kept up to date by the pulls it skips, so Discard can
          -- put it back.
          CREATE TABLE local_server_copies (
            table_name TEXT NOT NULL,
            row_key TEXT NOT NULL,
            row TEXT,
            PRIMARY KEY (table_name, row_key)
          );
          """)
    }
    registerAppleHealth(in: &m)
    PhoneRulesMigration.register(in: &m)
    MirrorMigrations.registerAfterStep3(in: &m)
    registerWatchGym(in: &m)
    registerDayMarks(in: &m)
    registerWatchMadeExercises(in: &m)
    return m
  }

  // MARK: - The 90-day purge (step 3: the server's daily job no longer runs it)

  /// Deleted substance foods and intake products go 90 days after their
  /// delete, as the server's `purge_deleted_substances` did; the foreign
  /// keys and `keep_skip_names` do the rest. Returns how many went.
  @discardableResult
  public func purgeDeleted(now: Date = Date()) throws -> Int {
    try writer.write { db in try Self.purgeDeleted(db, now: now) }
  }

  static func purgeDeleted(_ db: Database, now: Date) throws -> Int {
    let before = Stored.iso(now.addingTimeInterval(-Double(purgeAfterDays) * 86_400))
    try db.execute(
      sql: """
        DELETE FROM foods WHERE substance IS NOT NULL AND archived AND julianday(deleted_at) < julianday(?)
        """, arguments: [before])
    var n = db.changesCount
    try db.execute(
      sql: "DELETE FROM intake_products WHERE archived AND julianday(deleted_at) < julianday(?)", arguments: [before])
    n += db.changesCount
    return n
  }

  /// As the server's purge (migration 20261111004621).
  static let purgeAfterDays = 90
}
