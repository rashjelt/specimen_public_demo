// Backups out (docs/local-first-plan.md step 2): with an account, the cloud
// backup a minute after the last save (after each sync) and when the app
// goes away, paced by HealthCore/CloudPace.swift (nothing without a write,
// one upload per gap), tried again a minute after a failure, and the one-time download
// of every photo original; with or without one (step 4), the local backup
// file on request or Daily / Weekly when the app opens. None in the demo.
import Foundation
import HealthCore
import HealthData
import MachO
import Network
import Observation

@Observable final class Backups {
  private(set) var status: BackupStatus
  /// The photo originals' download, while it runs or after it stopped.
  private(set) var photos: PhotoDownload?
  /// The local file is being written.
  private(set) var writingFile = false
  /// Why the folder last picked in Files couldn't be used (answer 11a),
  /// shown in the backup card until a pick works.
  var folderRefusal: String?

  /// nil without an account: the local backup file only.
  let account: SignedInUser?
  private let database: LocalDatabase
  private let photoFiles: PhotoFiles
  private let readouts: Readouts
  private let store: BackupStore
  let transport: CloudTransport?
  private var timer: Task<Void, Never>?
  private var running = false
  /// A call that came while a backup ran, run once more after it.
  private var again: CloudTrigger?
  private var downloading = false
  private var stopped = false
  /// Delete all's server part is running: no backup or download starts
  /// (audit-delete-all plan, finding 5); `resume()` when it failed.
  private(set) var paused = false
  /// The photo originals' download, cancelled by `stop`.
  private var photoWork: Task<PhotoDownload?, Never>?

  /// How long after the last save (or a failure) the cloud backup runs.
  static let after: Duration = .seconds(60)

  init(
    account: SignedInUser?, database: LocalDatabase, photoFiles: PhotoFiles, readouts: Readouts, remote: SupabaseRemote?,
    online: Online
  ) throws {
    self.account = account
    self.database = database
    self.photoFiles = photoFiles
    self.readouts = readouts
    store = try BackupStore(userId: database.userId)
    status = store.read()
    transport = account.flatMap { a in remote?.cloudTransport(userId: a.id) { online.value } }
  }

  /// The phone backs up to this account (step 4): nothing is uploaded before.
  var owned: Bool { account != nil && status.cloudOwner == account?.id }

  /// Signing in settled it (no backup there, or the phone's data kept, or
  /// the backup restored): this account's cloud file is the phone's from now on.
  func own() {
    guard let account else { return }
    status = store.update { $0.own(account.id) }
    soon()
  }

  /// A phone that backed up before step 4 backed up to the account it's
  /// still signed in to.
  func adoptBackupsBeforeStep4() {
    guard let account, status.cloudOwner == nil, status.cloudAt != nil else { return }
    status = store.update { $0.own(account.id) }
  }

  /// A minute after the last change (each sync calls this; a later one moves it).
  func soon() {
    timer?.cancel()
    guard !stopped, !paused, owned else { return }
    wake(after: Self.after)
  }

  private func wake(after delay: Duration) {
    timer?.cancel()
    guard !stopped, !paused else { return }
    timer = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await now(.timer)
    }
  }

  /// Signed out (the session closing): nothing more runs, the photo
  /// originals' download cancelled.
  func stop() {
    stopped = true
    timer?.cancel()
    photoWork?.cancel()
  }

  /// Before Delete all's server part: nothing new starts, uploads already
  /// handed to the background session are cancelled (one landing after the
  /// bucket was emptied would put the backup back), and a backup running
  /// now is waited for.
  func pause() async {
    paused = true
    timer?.cancel()
    await CloudUploads.shared.cancelAll()
    while running || writingFile { try? await Task.sleep(for: .milliseconds(100)) }
    // Again: a leave's run may have handed an upload off for later while it
    // was waited for, and it would land after the bucket was emptied.
    await CloudUploads.shared.cancelAll()
    // Those hand-offs are gone: the next backup looks at the data again
    // instead of trusting its mark.
    status = store.update { $0.cloudMark = nil }
  }

  /// Delete all's server part failed: the backups go on as before.
  func resume() {
    paused = false
    soon()
  }

  /// The photo originals' download (cancelled by `stop`) has ended.
  func downloadsDone() async {
    _ = await photoWork?.value
  }

  /// The cloud backup now: Try again (`asked`), leaving the app, the timer.
  /// One at a time; a call while one runs runs once more after it. Inside
  /// the gap the timer waits for its end; a leave hands the upload off.
  func now(_ trigger: CloudTrigger = .asked) async {
    timer?.cancel()
    guard !stopped, !paused, let account, let transport, owned else { return }
    guard !running else {
      // The strongest call wins: a leave during a timer's run still hands off.
      again = [again, trigger].compactMap { $0 }.max(by: { Self.rank($0) < Self.rank($1) })
      return
    }
    running = true
    defer { running = false }
    var result: CloudResult
    var trigger = trigger
    repeat {
      if let next = again { trigger = next }
      again = nil
      let (database, store, id, trigger) = (database, store, account.id, trigger)
      result = await Task.detached(priority: .utility) {
        let key = try? BackupKey.key(userId: id)
        return await CloudBackup.run(
          database, account: id, key: key, build: AppBuild.id, store: store, transport: transport, trigger: trigger)
      }.value
      status = store.read()
    } while again != nil && !paused
    switch result {
    case .failed: soon()
    case .waiting(let at): wake(after: .seconds(max(1, at.timeIntervalSinceNow)))
    default: break
    }
  }

  private static func rank(_ trigger: CloudTrigger) -> Int {
    switch trigger {
    case .timer: 0
    case .leaving: 1
    case .asked: 2
    }
  }

  /// Back in the app: the status (an upload may have finished meanwhile),
  /// a failed backup tried again, and the local file if it's due.
  func opened() async {
    guard !paused else { return }
    status = store.read()
    if owned, status.cloudFailure != nil { await now(.timer) }
    if status.localDue(now: Date()) { await writeFile(automatic: true) }
  }

  /// Create / Update local backup file (`picked`: a folder chosen in Files).
  @discardableResult
  func writeFile(picked: Data? = nil, automatic: Bool = false) async -> LocalBackupFile.Outcome {
    guard !writingFile else { return .done }
    writingFile = true
    defer { writingFile = false }
    let (database, store, photos) = (database, store, photoFiles.root)
    let outcome = await Task.detached(priority: .userInitiated) {
      LocalBackupFile.run(database, photos: photos, store: store, appName: AppBuild.name, picked: picked, automatic: automatic)
    }.value
    status = store.read()
    return outcome
  }

  func setSchedule(_ schedule: BackupStatus.Schedule) {
    status = store.update { $0.schedule = schedule }
  }

  func recoveryCode() throws -> String {
    guard let account else { throw BackupError("No account") }
    return try BackupKey.recoveryCode(userId: account.id)
  }

  /// Every photo file the phone doesn't have yet, once (after each sync, and Try again).
  func downloadPhotos() {
    guard !downloading, !paused, !stopped else { return }
    downloading = true
    let (files, readouts) = (photoFiles, readouts)
    // Kept, so closing the session cancels the download itself (cancelling
    // the outer task wouldn't reach a detached one).
    let work = Task.detached(priority: .utility) { () -> PhotoDownload? in
      guard let paths = try? readouts.photoPreload() else { return nil }
      return await files.downloadAll(paths) { p in Task { @MainActor in self.photos = p } }
    }
    photoWork = work
    Task {
      defer { downloading = false }
      let result = await work.value
      // Hidden once everything is on the phone.
      photos = result.flatMap { $0.done < $0.total ? $0 : nil }
    }
  }
}

/// Whether the phone has a connection (NWPathMonitor's last answer).
nonisolated final class Online: @unchecked Sendable {
  private let lock = NSLock()
  private var on = true
  var value: Bool { lock.withLock { on } }
  func set(_ value: Bool) { lock.withLock { on = value } }
}

/// The app build, for the hidden `before-update` copy, and its shown name.
enum AppBuild {
  /// The binary's own id (LC_UUID), new with every build; the build number
  /// is always 1 in this project.
  nonisolated static let id: String = {
    let info = Bundle.main.infoDictionary ?? [:]
    let version = "\(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))"
    return "\(version) \(uuid(#dsohandle) ?? "no id")"
  }()

  /// The app's display name ("Specimen" today; it may change), for the local file's name.
  nonisolated static var name: String {
    let info = Bundle.main.infoDictionary ?? [:]
    return (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? "Health"
  }

  nonisolated private static func uuid(_ image: UnsafeRawPointer) -> String? {
    let header = image.assumingMemoryBound(to: mach_header_64.self).pointee
    var cursor = image.advanced(by: MemoryLayout<mach_header_64>.size)
    for _ in 0..<header.ncmds {
      let command = cursor.assumingMemoryBound(to: load_command.self).pointee
      if command.cmd == UInt32(LC_UUID) {
        return UUID(uuid: cursor.assumingMemoryBound(to: uuid_command.self).pointee.uuid).uuidString
      }
      cursor = cursor.advanced(by: Int(command.cmdsize))
    }
    return nil
  }
}
