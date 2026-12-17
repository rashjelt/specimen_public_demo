// A UserSession lives while the phone's data is open (AppModel.swift opens
// it): the database, its readouts, the saves and what follows them, and
// Oura's fetch and archive.
import AppleHealth
import Foundation
import HealthCore
import HealthData
import Network
import Observation

@Observable final class UserSession {
  /// The signed-in account; nil without one and in the demo.
  let account: SignedInUser?
  let readouts: Readouts
  /// The phone's copies of progress photo files.
  let photoFiles: PhotoFiles
  /// Blood pressure and food written to Apple Health after each save; none in the demo.
  let appleHealth: AppleHealth?
  /// The local backup file, and with an account the cloud backup and the photo originals; none in the demo.
  let backups: Backups?
  let database: LocalDatabase
  /// The server, with an account only (Oura's rows, the cloud backup).
  private let remote: SupabaseRemote?
  let isDemo: Bool
  /// Settings → Gym → Gym frequency: sessions a week, kept on this phone per
  /// database (the demo has its own), so Today and Insights follow it at once.
  var gymFrequency: Int {
    didSet { UserDefaults.standard.set(gymFrequency, forKey: GymFrequency.key(database.userId)) }
  }
  /// Settings → Gym → Hard sets per muscle: the muscles left out, kept the same way.
  var hardSetsOff: Set<String> {
    didSet { HardSetMuscles.save(hardSetsOff, database.userId) }
  }
  /// Settings → Today → Last week review: Today's Monday card, kept the same
  /// way; the demo's stays across its launches (`makeDemo` leaves it).
  var weeklyReviewOn: Bool {
    didSet { UserDefaults.standard.set(weeklyReviewOn, forKey: WeeklyReviewSetting.key(database.userId)) }
  }

  private(set) var syncing = false
  /// The saves the step 3 update undid, until the card's OK.
  private(set) var undoneSaves: [String]
  /// The progress photo camera is open (over every tab).
  var cameraOpen = false
  /// The fetch running now: two at once would insert the same new workout
  /// twice (its unique key refuses the second), so Sync now waits for it.
  private var ouraFetch: Task<Void, Never>?
  private let network = NWPathMonitor()
  private let online: Online

  /// The phone's data: a new database's rows get the account's id, or a
  /// new one without an account (an existing database keeps its own).
  convenience init(account: SignedInUser?, remote: SupabaseRemote?) throws {
    let database = try LocalDatabase(userId: account?.id ?? UUID().uuidString.lowercased())
    try self.init(account: account, remote: account == nil ? nil : remote, database: database, demo: false)
  }

  /// The demo's session on its made-up year.
  convenience init(demo database: LocalDatabase) throws {
    try self.init(account: nil, remote: nil, database: database, demo: true)
  }

  private init(account: SignedInUser?, remote: SupabaseRemote?, database: LocalDatabase, demo: Bool) throws {
    self.account = account
    self.remote = remote
    self.database = database
    isDemo = demo
    gymFrequency = GymFrequency.stored(database.userId)
    hardSetsOff = HardSetMuscles.stored(database.userId)
    weeklyReviewOn = WeeklyReviewSetting.stored(database.userId)
    let readouts = Readouts(database)
    let photoFiles = try PhotoFiles(remote: remote, userId: database.userId)
    self.readouts = readouts
    self.photoFiles = photoFiles
    appleHealth = demo ? nil : AppleHealth(database: database)
    let online = Online()
    self.online = online
    backups =
      demo
      ? nil
      : try Backups(account: account, database: database, photoFiles: photoFiles, readouts: readouts, remote: remote, online: online)
    undoneSaves = (try? database.undoneSaves()) ?? []
    network.pathUpdateHandler = { path in online.set(path.status == .satisfied) }
    network.start(queue: DispatchQueue(label: "UserSession.network"))
    // Deleted substance items 90 days on (the server's daily job did it).
    Task.detached(priority: .utility) { _ = try? database.purgeDeleted() }
  }

  /// On open and back in the app: what the phone takes from the server once
  /// (the label history, Oura's archive), whether Oura is connected, Oura's
  /// new days (`fetchOura`), then what follows a save (`afterSave`). The
  /// demo has only the last part. Offline nothing is shown: everything on
  /// the phone works, and the next open tries again.
  func sync() async {
    guard !syncing else { return }
    syncing = true
    defer { syncing = false }
    if let remote, !isDemo {
      try? await ServerDownloads.history(remote: remote, into: database)
      await checkOuraConnection(remote.oura())
      downloadOuraArchive()
      await fetchOura()
    }
    await afterSave()
    // Speed over data: every thumbnail and each pose's latest photo are on
    // the phone before they're opened, then every original (once). Read off
    // the main thread: right after a pull every screen's readout is being
    // re-read, and this read would wait for one of them.
    if let backups, account != nil {
      backups.downloadPhotos()
    } else {
      let files = photoFiles
      let readouts = readouts
      Task.detached(priority: .utility) {
        if let paths = try? readouts.photoPreload() { await files.load(paths) }
      }
    }
  }

  /// What follows a save or a pull: nights out settle (a night whose end
  /// moved with its sleep or 3 h without a log re-days its food), the
  /// cloud backup a minute after the last change, the changes written to
  /// Apple Health and the Watch's new data saved, offline too; the Watch
  /// app sent its snapshot and workouts when they changed (WatchLink).
  func afterSave() async {
    let database = database
    _ = await Task.detached(priority: .utility) { (try? database.settleRecentNights()) ?? 0 }.value
    backups?.soon()
    await appleHealth?.writeChanges()
    await appleHealth?.importWatch()
    await WatchLink.shared.afterSave(self)
  }

  /// The one-time Not saved card's OK.
  func dismissUndoneSaves() {
    undoneSaves = []
    try? database.clearUndoneSaves()
  }

  /// Oura's new days, fetched by the phone itself (local-first step 5): on
  /// open, back in the app and every minute while it's on screen, when the
  /// last fetch is over 45 s old; nights out settle after a change. Offline
  /// or not connected: nothing; the next minute asks again. `days`: Sync
  /// now, at once; its errors are thrown for Settings to show.
  @discardableResult
  /// Days fetched, or nil when nothing was (skipped, or Oura isn't
  /// connected any more: Settings then shows Connect Oura).
  func fetchOura(days: Int? = nil) async throws -> Int? {
    guard let remote, !isDemo else { throw OuraRemoteError.server(isDemo ? "Not used in the demo." : "Oura needs an account.") }
    while let running = ouraFetch {
      if days == nil { return nil }
      await running.value
    }
    let (done, finish) = AsyncStream<Void>.makeStream()
    ouraFetch = Task { for await _ in done {} }
    defer {
      finish.finish()
      ouraFetch = nil
    }
    let oura = remote.oura()
    let database = database
    let outcome = try await OuraFetch.run(database: database, token: { try await oura.ouraToken() }, days: days)
    if outcome?.changed == true || (days != nil && outcome != nil) { await afterSave() }
    return outcome?.days
  }

  /// The every-minute fetch: its errors are already in Settings → Oura.
  func fetchOura() async {
    _ = try? await fetchOura(days: nil)
  }

  /// Whether the server holds an Oura connection, once per open: the
  /// phone's row added or removed to match (connected or disconnected
  /// elsewhere, or a restored backup's row). Offline: as it is.
  private func checkOuraConnection(_ oura: OuraRemote) async {
    guard let status = try? await oura.status(), status.configured else { return }
    if status.connected {
      if (try? database.ouraState()) == nil { try? database.ouraConnected() }
    } else {
      try? database.ouraDisconnected()
    }
  }

  /// Oura's archive on the server, once: "Downloading: 120 of 4,000" in
  /// Settings → Oura while it comes, red with Try again if it stops.
  private(set) var ouraArchive: PhotoDownload?
  private var downloadingArchive = false
  /// The archive's download, kept so `closeAndWait` can cancel it.
  private var archiveWork: Task<PhotoDownload?, Never>?

  func downloadOuraArchive() {
    guard let remote, !downloadingArchive, backups?.paused != true, !closed else { return }
    downloadingArchive = true
    let database = database
    let work = Task.detached(priority: .utility) {
      await ServerDownloads.ouraArchive(from: remote, into: database) { p in Task { @MainActor in self.ouraArchive = p } }
    }
    archiveWork = work
    Task {
      defer { downloadingArchive = false }
      ouraArchive = await work.value
    }
  }

  /// Connect Oura came back connected: the phone's row, then its first
  /// fetch; throws (no fetch) when the row can't be kept (answer 11a).
  func ouraConnected() async throws {
    try database.ouraConnected()
    await fetchOura()
  }

  /// Disconnect on the server, then the phone's row; Oura's days stay.
  func disconnectOura() async throws {
    try await oura().disconnect()
    try database.ouraDisconnected()
  }

  // MARK: - Saves (on the phone; `afterSave` follows)

  /// A weigh-in logged on Body, as typed; its id, for Body's Undo bar.
  @discardableResult
  func addWeight(kg: Double, day: String) throws -> String {
    let id = try database.addWeight(kg: kg, day: day)
    afterClose()
    return id
  }

  /// Swiped away on Body.
  func deleteWeight(id: String) throws {
    try database.deleteWeight(id: id)
    afterClose()
  }

  /// Changed in Body's edit sheet: kg as typed and the time.
  func updateWeight(id: String, kg: Double, measuredAt: String) throws {
    try database.updateWeight(id: id, kg: kg, measuredAt: measuredAt)
    afterClose()
  }

  /// Body → Progress photos: gone from the phone at once, its files too.
  func deletePhoto(id: String) throws {
    let paths = try database.deletePhoto(id: id)
    let files = photoFiles
    Task { await files.remove(paths) }
    afterClose()
  }

  /// A photo from the camera or the library: its two files go into the
  /// phone's copies under new paths, then its row. Photos are never sent.
  func savePhoto(_ jpegs: PhotoJpegs, pose: String, takenAt: Date) throws {
    let paths = database.newPhotoPaths(pose: pose, takenAt: takenAt)
    let files = photoFiles
    do {
      try files.store(jpegs.full, path: paths.path)
      try files.store(jpegs.thumb, path: paths.thumbPath)
      try database.savePhoto(
        pose: pose, takenAt: takenAt, path: paths.path, thumbPath: paths.thumbPath, width: jpegs.width, height: jpegs.height)
    } catch {
      Task { await files.remove([paths.path, paths.thumbPath]) }
      throw error
    }
    afterClose()
  }

  /// A save: on the phone at once, `afterSave` once the screen has settled.
  @discardableResult
  func write<T>(_ change: (LocalDatabase) throws -> T) throws -> T {
    let result = try change(database)
    afterClose()
    return result
  }

  /// A tap's write (a supplement tick) off the main thread, so the screen
  /// draws the tap first. On the main thread a write waits for the database
  /// (a sync's pull, the readouts' reads) and held the tick about a second
  /// (2026-11-12). Throws like `write`.
  func writeOffMain(_ change: @escaping @Sendable (LocalDatabase) throws -> Void) async throws {
    let database = database
    try await Task.detached(priority: .userInitiated) { try change(database) }.value
    afterClose()
  }

  /// A screen's save on the main thread, for a screen with a red line: the
  /// change's value, or the line's text.
  func save<T>(_ change: (LocalDatabase) throws -> T) -> (value: T?, error: String?) {
    do {
      try Self.failSavesCheck()
      return (try write(change), nil)
    } catch {
      return (nil, Self.saveFailedText(error))
    }
  }

  /// A tap's save off the main thread (`writeOffMain`): nil once saved,
  /// else the red line's text.
  func saveOffMain(_ change: @escaping @Sendable (LocalDatabase) throws -> Void) async -> String? {
    do {
      try Self.failSavesCheck()
      try await writeOffMain(change)
      return nil
    } catch {
      return Self.saveFailedText(error)
    }
  }

  static func saveFailedText(_ error: Error) -> String { "Couldn't save on this phone: \(error)" }

  /// Debug only: SIMCTL_CHILD_SPECIMEN_FAIL_SAVES=1 fails every save through
  /// `save` and `saveOffMain`, to see the red line in the Simulator.
  private static func failSavesCheck() throws {
    #if DEBUG
      if ProcessInfo.processInfo.environment["SPECIMEN_FAIL_SAVES"] != nil { throw CocoaError(.fileWriteUnknown) }
    #endif
  }

  /// The goal you see today, kept once per change (the stored one is
  /// compared first, so an unchanged goal queues nothing). Food and Today.
  func keepGoal(_ snapshot: GoalSnapshot?) {
    #if DEBUG
      // Read-only checks in the Simulator (SIMCTL_CHILD_SPECIMEN_NO_VIEW_SAVES=1).
      if ProcessInfo.processInfo.environment["SPECIMEN_NO_VIEW_SAVES"] != nil { return }
    #endif
    guard let snapshot else { return }
    keep { try $0.keepGoalSnapshot(snapshot) }
  }

  /// A look at the phone's data before a save.
  func read<T>(_ query: (LocalDatabase) throws -> T) throws -> T {
    try query(database)
  }

  /// A background save (the goal you see), off the main thread: it runs
  /// each time a readout arrives, and on the main thread it waited for the
  /// database with the screen (2026-11-12). `afterSave` only when
  /// something changed.
  func keep(_ change: @escaping @Sendable (LocalDatabase) throws -> Bool) {
    let database = database
    Task {
      let changed = await Task.detached(priority: .utility) { (try? change(database)) == true }.value
      if changed { afterClose() }
    }
  }

  private var pendingAfterSave: Task<Void, Never>?

  /// Most saves close a sheet (Log, Save): `afterSave` waits until it has
  /// closed, since what it changes redraws every tab, and under the closing
  /// sheet that made Log feel slow (2026-11-11). Saves close together share
  /// one pass.
  private func afterClose(delay: Duration = .milliseconds(600)) {
    pendingAfterSave?.cancel()
    pendingAfterSave = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      await afterSave()
    }
  }

  /// The workout's autosave: each change is kept on the phone at once
  /// (`change`); `afterSave` follows 1.5 s after the last one, or at once
  /// with `now` (Done, leaving the workout, the app going away).
  func saveSoon(now: Bool = false, _ change: (LocalDatabase) throws -> Void) throws {
    try change(database)
    afterClose(delay: now ? .zero : .milliseconds(1500))
  }

  /// Food → Export and Copy this meal as JSON: read from the phone's copy, offline too.
  func exportDoc(from: String, to: String) async throws -> ExportDoc { try await database.exportDoc(from: from, to: to) }
  func exportMeal(id: String) throws -> ExportDoc? { try database.exportMeal(id: id) }
  func rawExport(from: String, to: String) async throws -> String { try await database.rawExport(from: from, to: to) }

  /// The Oura calls against the Edge Function `oura` (Settings → Oura):
  /// online only, none in the demo.
  func oura() throws -> OuraRemote {
    guard let remote else { throw OuraRemoteError.server(isDemo ? "Not used in the demo." : "Oura needs an account.") }
    return remote.oura()
  }

  /// The phone has data of its own (signing in asks before replacing it).
  func hasData() -> Bool {
    (try? database.hasData()) ?? true
  }

  private(set) var closed = false

  /// Delete all: the photo originals' and Oura archive's downloads cancelled
  /// and waited for before the session closes, so neither writes into the
  /// phone's folder after it's removed (audit-delete-all, finding 4).
  func closeAndWait() async {
    closed = true
    archiveWork?.cancel()
    backups?.stop()
    _ = await archiveWork?.value
    await backups?.downloadsDone()
    await photoFiles.stop()
    close()
  }

  /// Sign-out keeps the phone's data; Leave the demo deletes the demo's.
  /// The downloads are cancelled (`Backups.stop` the photos').
  func close() {
    closed = true
    archiveWork?.cancel()
    let files = photoFiles
    Task { await files.stop() }
    network.cancel()
    pendingAfterSave?.cancel()
    backups?.stop()
    try? database.close()
    if isDemo { try? LocalDatabase.delete(userId: database.userId) }
  }
}
