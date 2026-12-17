// The local backup file (docs/local-first-plan.md step 2): the database and
// the progress photos in one Apple Archive, not encrypted (4b), named
// "<app name> backup", in a folder picked in Files the first time. The
// folder is kept as a bookmark, so the file is updated in place on request
// or Daily / Weekly when the app opens, and stays if the app is deleted.
import Foundation
import HealthCore

public enum LocalBackupFile {
  public enum Outcome: Equatable, Sendable {
    case done, folderGone, writeFailed
  }

  /// "Specimen backup.aar" from the app's display name, which may change.
  public static func fileName(appName: String) -> String { "\(appName) backup.aar" }

  /// A folder picked in Files, kept for the next updates.
  public static func bookmark(_ folder: URL) throws -> Data {
    let scoped = folder.startAccessingSecurityScopedResource()
    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
    return try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  /// The kept folder, or nil when it's gone: deleted, moved or renamed (its
  /// bookmark resolves stale), or in a trash.
  static func folder(_ bookmark: Data) -> URL? {
    var stale = false
    guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale),
      !stale, !url.pathComponents.contains(".Trash")
    else { return nil }
    return url
  }

  /// Makes or updates the file. `picked`: a folder just picked (the first
  /// file, or choosing it again); else the kept one. A failure is kept in
  /// the status and never shown as done.
  @discardableResult
  public static func run(
    _ database: LocalDatabase, photos: URL?, store: BackupStore, appName: String, picked: Data? = nil, automatic: Bool = false,
    now: Date = Date()
  ) -> Outcome {
    let outcome: Outcome
    if let bookmark = picked ?? store.read().folder {
      outcome = write(database, photos: photos, bookmark: bookmark, name: fileName(appName: appName))
    } else {
      outcome = .folderGone
    }
    store.update { s in
      if let picked { s.folder = picked }
      switch outcome {
      case .done:
        s.localAt = now
        s.localFailure = nil
      case .folderGone:
        s.localFailure = BackupStatus.failure(.folderGone, at: now, after: s.localFailure, automatic: automatic)
      case .writeFailed:
        s.localFailure = BackupStatus.failure(.writeFailed, at: now, after: s.localFailure, automatic: automatic)
      }
    }
    return outcome
  }

  /// The new file is made in the app's temporary folder, then copied next
  /// to the old one and swapped in, so a failure leaves the old file.
  static func write(_ database: LocalDatabase, photos: URL?, bookmark: Data, name: String) -> Outcome {
    guard let folder = folder(bookmark) else { return .folderGone }
    let scoped = folder.startAccessingSecurityScopedResource()
    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else { return .folderGone }
    guard let stage = try? BackupArchive.scratch() else { return .writeFailed }
    defer { try? FileManager.default.removeItem(at: stage) }
    let made = stage.appendingPathComponent(name)
    do {
      try BackupArchive.write(database, photos: photos, to: made)
    } catch {
      return .writeFailed
    }
    let target = folder.appendingPathComponent(name)
    var failed: Error?
    var coordinated: NSError?
    NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &coordinated) { url in
      let fm = FileManager.default
      let partial = folder.appendingPathComponent(".\(name).partial")
      do {
        try? fm.removeItem(at: partial)
        try fm.copyItem(at: made, to: partial)
        if fm.fileExists(atPath: url.path) {
          _ = try fm.replaceItemAt(url, withItemAt: partial)
        } else {
          try fm.moveItem(at: partial, to: url)
        }
      } catch {
        try? fm.removeItem(at: partial)
        failed = error
      }
    }
    return failed == nil && coordinated == nil ? .done : .writeFailed
  }
}
