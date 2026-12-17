// Where the backups stand (HealthCore/BackupStatus.swift), kept as a small
// JSON file in the user's folder: outside the database, so a backup never
// carries its own status, and readable when iOS wakes the app for a
// finished upload.
import Foundation
import HealthCore

public final class BackupStore: @unchecked Sendable {
  let file: URL
  /// One lock for every store: the app's and the background session's
  /// write the same file.
  private static let lock = NSLock()

  public init(file: URL) { self.file = file }

  public convenience init(userId: String) throws {
    self.init(file: try LocalDatabase.folder(for: userId, create: true).appendingPathComponent(Self.fileName))
  }

  /// The signed-in account's store, nil once its folder is gone (signed out).
  static func existing(userId: String) -> BackupStore? {
    guard let folder = try? LocalDatabase.folder(for: userId, create: false),
      FileManager.default.fileExists(atPath: folder.path)
    else { return nil }
    return BackupStore(file: folder.appendingPathComponent(fileName))
  }

  static let fileName = "Backup status.json"

  public func read() -> BackupStatus {
    Self.lock.withLock { load() }
  }

  /// Changes the status and saves it; returns the new one.
  @discardableResult
  public func update(_ change: (inout BackupStatus) -> Void) -> BackupStatus {
    Self.lock.withLock {
      var status = load()
      change(&status)
      if let data = try? JSONEncoder().encode(status) {
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      }
      return status
    }
  }

  private func load() -> BackupStatus {
    guard let data = try? Data(contentsOf: file) else { return BackupStatus() }
    return (try? JSONDecoder().decode(BackupStatus.self, from: data)) ?? BackupStatus()
  }
}
