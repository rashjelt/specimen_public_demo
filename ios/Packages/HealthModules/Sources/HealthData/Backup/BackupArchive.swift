// What a backup holds (docs/local-first-plan.md step 2): a consistent copy of
// the database (SQLite's backup, taken while the app keeps writing), and for
// the local backup file the progress photos too, in one Apple Archive
// (LZFSE, not encrypted, 4b). The cloud backup is the database alone.
import AppleArchive
import Foundation
import GRDB
import System

public enum BackupArchive {
  /// Inside the archive: the database file and the photo folder.
  static let databaseName = "health.sqlite"
  static let photosName = "Photos"

  /// The database as one file's bytes, read while writes go on.
  public static func snapshot(_ database: LocalDatabase) throws -> Data {
    let folder = try scratch()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent(databaseName)
    try copyDatabase(database, to: file)
    return try Data(contentsOf: file)
  }

  /// SQLite's backup into a new file in rollback mode (one file, no -wal).
  static func copyDatabase(_ database: LocalDatabase, to file: URL) throws {
    let target = try DatabaseQueue(path: file.path)
    try database.writer.backup(to: target)
    try target.writeWithoutTransaction { try $0.execute(sql: "PRAGMA journal_mode = DELETE") }
    try target.close()
    // The backup copies the source's WAL header, so SQLite may leave an
    // empty -shm (or -wal) behind; the backup is the one file.
    for suffix in ["-shm", "-wal"] {
      try? FileManager.default.removeItem(atPath: file.path + suffix)
    }
  }

  /// Writes the database and the photo folder into an archive at `file`
  /// (replaced if it's there).
  public static func write(_ database: LocalDatabase, photos: URL?, to file: URL) throws {
    let stage = try scratch()
    defer { try? FileManager.default.removeItem(at: stage) }
    try copyDatabase(database, to: stage.appendingPathComponent(databaseName))
    if let photos, FileManager.default.fileExists(atPath: photos.path) {
      try link(photos, into: stage.appendingPathComponent(photosName, isDirectory: true))
    }
    try archive(stage, to: file)
  }

  /// Unpacks an archive into `folder` (made if needed).
  public static func extract(_ file: URL, into folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    guard
      let read = ArchiveByteStream.fileStream(
        path: FilePath(file.path), mode: .readOnly, options: [], permissions: FilePermissions(rawValue: 0o644))
    else { throw BackupError("Couldn't open the backup file") }
    defer { try? read.close() }
    guard let unpacked = ArchiveByteStream.decompressionStream(readingFrom: read) else {
      throw BackupError("Couldn't read the backup file")
    }
    defer { try? unpacked.close() }
    guard let decode = ArchiveStream.decodeStream(readingFrom: unpacked) else { throw BackupError("Couldn't read the backup file") }
    defer { try? decode.close() }
    guard let extract = ArchiveStream.extractStream(extractingTo: FilePath(folder.path), flags: [.ignoreOperationNotPermitted])
    else { throw BackupError("Couldn't unpack the backup file") }
    defer { try? extract.close() }
    _ = try ArchiveStream.process(readingFrom: decode, writingTo: extract)
  }

  private static func archive(_ folder: URL, to file: URL) throws {
    try? FileManager.default.removeItem(at: file)
    guard
      let out = ArchiveByteStream.fileStream(
        path: FilePath(file.path), mode: .writeOnly, options: [.create, .truncate], permissions: FilePermissions(rawValue: 0o644)),
      let packed = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: out),
      let encode = ArchiveStream.encodeStream(writingTo: packed),
      let keys = ArchiveHeader.FieldKeySet("TYP,PAT,LNK,DAT,MOD,MTM")
    else { throw BackupError("Couldn't make the backup file") }
    do {
      try encode.writeDirectoryContents(archiveFrom: FilePath(folder.path), keySet: keys)
    } catch {
      try? encode.close()
      try? packed.close()
      try? out.close()
      throw error
    }
    // In this order: each stream flushes into the next.
    try encode.close()
    try packed.close()
    try out.close()
  }

  /// The photo files as hard links in the staging folder (no copy of the
  /// bytes); a copy where a link can't be made.
  private static func link(_ source: URL, into target: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    let base = source.standardizedFileURL.path
    guard let walk = fm.enumerator(at: source, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
    for case let url as URL in walk {
      let relative = String(url.standardizedFileURL.path.dropFirst(base.count + 1))
      let to = target.appendingPathComponent(relative)
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
      } else {
        do { try fm.linkItem(at: url, to: to) } catch { try fm.copyItem(at: url, to: to) }
      }
    }
  }

  /// A new, empty folder in the app's temporary folder.
  static func scratch() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }
}
