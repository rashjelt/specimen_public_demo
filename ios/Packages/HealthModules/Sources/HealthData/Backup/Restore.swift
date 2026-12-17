// Restore (docs/local-first-plan.md step 4): from a local backup file, or on
// sign-in from the cloud. The backup is checked before anything is replaced:
// it opens, SQLite's integrity check passes, and this app version can read
// it (no database change the app doesn't know, then the app's own changes
// run on it in a scratch folder). Only then is the phone's database kept as
// a copy (`Before restore.sqlite`, the newest one) and replaced.
import CryptoKit
import Foundation
import GRDB

public enum Restore {
  /// Why a backup was refused; nothing was replaced.
  public enum Refusal: Error, Equatable, Sendable {
    /// Not a backup, or damaged.
    case notABackup
    /// Made by a newer version of the app.
    case newerApp
    /// The key or recovery code doesn't open the cloud backup.
    case wrongCode

    public var text: String {
      switch self {
      case .notABackup: "This file isn't a backup the app can open."
      case .newerApp: "This backup is from a newer version of the app. Update the app first."
      case .wrongCode: "That code doesn't open this backup."
      }
    }
  }

  /// A checked backup, ready to go in: its database (already brought up to
  /// this app's schema) and photos in a scratch folder.
  public struct Checked: Sendable {
    let scratch: URL
    let database: URL
    let photos: URL?

    /// The scratch folder, once it isn't needed (refused or installed).
    public func discard() { try? FileManager.default.removeItem(at: scratch) }
  }

  /// The copy a restore keeps of what was on the phone (deleted by Delete all my data).
  static let keptName = "Before restore.sqlite"

  /// A checked backup that couldn't go in (the disk, a file the phone couldn't
  /// write): `install` replaces nothing when it throws.
  public static let couldntInstall = "The backup couldn't be put on this phone. Nothing was replaced."

  // MARK: - Checking

  /// A local backup file (an Apple Archive: the database and photos).
  public static func check(archive file: URL) throws -> Checked {
    let scratch = try BackupArchive.scratch()
    do {
      let scoped = file.startAccessingSecurityScopedResource()
      defer { if scoped { file.stopAccessingSecurityScopedResource() } }
      do { try BackupArchive.extract(file, into: scratch) } catch { throw Refusal.notABackup }
      let photos = scratch.appendingPathComponent(BackupArchive.photosName, isDirectory: true)
      let database = scratch.appendingPathComponent(BackupArchive.databaseName)
      try check(database)
      return Checked(
        scratch: scratch, database: database, photos: FileManager.default.fileExists(atPath: photos.path) ? photos : nil)
    } catch {
      try? FileManager.default.removeItem(at: scratch)
      throw error
    }
  }

  /// A cloud backup (sealed on the phone with the account's key).
  public static func check(sealed: Data, key: SymmetricKey) throws -> Checked {
    let plain: Data
    do { plain = try BackupCrypto.open(sealed, key: key) } catch { throw Refusal.wrongCode }
    let scratch = try BackupArchive.scratch()
    do {
      let database = scratch.appendingPathComponent(BackupArchive.databaseName)
      try plain.write(to: database)
      try check(database)
      return Checked(scratch: scratch, database: database, photos: nil)
    } catch {
      try? FileManager.default.removeItem(at: scratch)
      throw error
    }
  }

  /// Opens, passes the integrity check, has no change this app doesn't
  /// know, and takes this app's changes (run here, on the scratch copy).
  static func check(_ file: URL) throws {
    guard FileManager.default.fileExists(atPath: file.path) else { throw Refusal.notABackup }
    let applied: [String]
    do {
      var config = Configuration()
      config.readonly = true
      let queue = try DatabaseQueue(path: file.path, configuration: config)
      defer { try? queue.close() }
      applied = try queue.read { db in
        guard try String.fetchOne(db, sql: "PRAGMA integrity_check") == "ok" else { throw Refusal.notABackup }
        return try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
      }
    } catch let refusal as Refusal {
      throw refusal
    } catch {
      throw Refusal.notABackup
    }
    let known = Set(LocalDatabase.migrator.migrations)
    if applied.isEmpty { throw Refusal.notABackup }
    if applied.contains(where: { !known.contains($0) }) { throw Refusal.newerApp }
    do {
      let queue = try DatabaseQueue(path: file.path)
      defer { try? queue.close() }
      try LocalDatabase.migrate(queue, copies: nil)
      try queue.writeWithoutTransaction { try $0.execute(sql: "PRAGMA journal_mode = DELETE") }
    } catch {
      throw Refusal.notABackup
    }
  }

  // MARK: - Replacing

  /// Puts a checked backup into the phone's open database (`folder` is its
  /// folder): the database is kept as `Before restore.sqlite`, the backup's
  /// photos are added (the phone's own photo files stay, so the kept copy's
  /// photos are still there), and last SQLite's backup copies the backup over
  /// the database in one transaction (an online restore: no file is swapped
  /// under the open connections). Last, so a throw anywhere leaves the
  /// database as it was. The database is then opened anew (its owner may differ).
  public static func install(_ checked: Checked, into database: LocalDatabase, folder: URL) throws {
    let fm = FileManager.default
    let kept = folder.appendingPathComponent(keptName)
    try? fm.removeItem(at: kept)
    try BackupArchive.copyDatabase(database, to: kept)
    if let photos = checked.photos { try addPhotos(photos, into: folder.appendingPathComponent(PhotoFiles.folderName, isDirectory: true)) }
    var config = Configuration()
    config.readonly = true
    let source = try DatabaseQueue(path: checked.database.path, configuration: config)
    defer { try? source.close() }
    try source.backup(to: database.writer)
    // SQLite's backup writes past GRDB's commit hook.
    database.changes.count()
  }

  /// Copies the backup's photo files the phone doesn't have.
  static func addPhotos(_ source: URL, into target: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    let base = source.standardizedFileURL.path
    guard let walk = fm.enumerator(at: source, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
    for case let url as URL in walk {
      let to = target.appendingPathComponent(String(url.standardizedFileURL.path.dropFirst(base.count + 1)))
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
      } else if !fm.fileExists(atPath: to.path) {
        try fm.copyItem(at: url, to: to)
      }
    }
  }

  /// When a local backup file was last written (the restore question's date).
  public static func fileDate(_ file: URL) -> Date? {
    let scoped = file.startAccessingSecurityScopedResource()
    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
    return try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
  }

  /// The phone's own folder (its database closed before `install`).
  public static func phoneFolder() throws -> URL {
    try LocalDatabase.folder(for: LocalDatabase.phoneId, create: true)
  }
}
