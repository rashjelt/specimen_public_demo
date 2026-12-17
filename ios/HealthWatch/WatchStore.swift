// The Watch's own files (docs/watch-gym-plan.md step 2, answer 1a): the
// latest snapshot from the phone and every workout the phone hasn't taken
// yet, as JSON in Application Support/Watch/, so a workout survives with the
// phone left at home and the app closed. WatchModel writes here before a
// change shows; a write that fails leaves the change unshown.
// The workouts' file is read part by part (HealthCore's WatchKept.swift,
// docs/audit-save-failures-plan.md step 5): one with a part left out is
// written aside to `workouts-unreadable-<time>.json`, never over another,
// before the next save; one that can't be read stops saves for this run.
import Foundation
import HealthCore

final class WatchStore {
  let folder: URL
  /// The workouts' file as read, still to be written aside.
  private var aside: Data?
  /// The workouts' file couldn't be read: nothing is written over it.
  private var blocked = false

  init(folder: URL) { self.folder = folder }

  /// The Watch's real files; nil with made-up data (HEALTH_WATCH_DEMO set),
  /// which never touches them.
  static func live() -> WatchStore? {
    guard ProcessInfo.processInfo.environment[WatchDemo.variable] == nil,
      let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    else { return nil }
    return WatchStore(folder: base.appendingPathComponent("Watch", isDirectory: true))
  }

  private var snapshotFile: URL { folder.appendingPathComponent("snapshot.json") }
  private var keptFile: URL { folder.appendingPathComponent("workouts.json") }

  /// The phone sends its snapshot again, so one that can't be read is none.
  func loadSnapshot() -> WatchGymSnapshot? {
    guard let data = try? Data(contentsOf: snapshotFile) else { return nil }
    return try? WatchLinkPayload.decode(WatchGymSnapshot.self, data)
  }

  func loadKept() -> WatchKeptRead {
    let read = WatchKept.read(Result { try Data(contentsOf: keptFile) })
    aside = read.aside
    blocked = read.blocked
    return read
  }

  func save(_ snapshot: WatchGymSnapshot) throws { try write(snapshot, snapshotFile) }

  /// Nothing kept is no file (it reads back the same), so after Delete all
  /// clears everything the Watch holds no file of the erased data.
  func save(_ kept: WatchKept) throws {
    if blocked { throw CocoaError(.fileReadUnknown) }
    if let aside {
      try writeAside(aside)
      self.aside = nil
    }
    guard kept == WatchKept() else { return try write(kept, keptFile) }
    try remove(keptFile)
  }

  /// Delete all on the phone (WatchModel `receiveErased`).
  func removeSnapshot() throws { try remove(snapshotFile) }

  private func remove(_ file: URL) throws {
    guard FileManager.default.fileExists(atPath: file.path) else { return }
    try FileManager.default.removeItem(at: file)
  }

  /// Under a name no file has yet; `.withoutOverwriting` refuses one made
  /// in between.
  private func writeAside(_ data: Data) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let now = Date()
    for attempt in 0..<100 {
      let file = folder.appendingPathComponent(WatchKept.asideName(at: now, attempt: attempt))
      if FileManager.default.fileExists(atPath: file.path) { continue }
      return try data.write(to: file, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
    }
    throw CocoaError(.fileWriteFileExists)
  }

  /// Written whole to a new file that then replaces the old, so a write cut
  /// short never leaves half a file.
  private func write<T: Encodable>(_ value: T, _ file: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try WatchLinkPayload.encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
