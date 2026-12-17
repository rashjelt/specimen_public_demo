// Restore, the account made optional and Delete all my data (local-first
// plan step 4), the parts a user can't see go wrong: a wrong code, a damaged
// file and a newer app's file are refused with nothing replaced; a restore
// equals its backup and keeps what was there; nothing is uploaded until
// signing in has settled whose data the phone keeps; delete all removes
// every item, and when the server's part fails, nothing.
import CryptoKit
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

/// The phone's folder in a temporary place: its database (closed) with `kg` weigh-ins and one photo file.
private func phoneFolder(_ root: URL, kg: [Double], photo: String = "mine/front/a.jpg") throws -> URL {
  let folder = root.appendingPathComponent("Phone", isDirectory: true)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let database = try LocalDatabase(
    userId: "00000000-0000-0000-0000-0000000000aa", writer: DatabasePool(path: folder.appendingPathComponent("health.sqlite").path))
  for (i, k) in kg.enumerated() { try database.addWeight(kg: k, day: "2026-11-\(10 + i)") }
  try database.close()
  let file = folder.appendingPathComponent("Photos/\(photo)")
  try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data(photo.utf8).write(to: file)
  return folder
}

private func rows(_ folder: URL) throws -> [String: [String]] {
  let queue = try DatabaseQueue(path: folder.appendingPathComponent("health.sqlite").path)
  defer { try? queue.close() }
  return try everything(queue)
}

/// A local backup file of `database` with one photo, as Settings makes it.
private func archive(_ database: LocalDatabase, in root: URL) throws -> URL {
  let photos = root.appendingPathComponent("their-photos", isDirectory: true)
  let file = photos.appendingPathComponent("theirs/side/b.jpg")
  try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data("theirs".utf8).write(to: file)
  let out = root.appendingPathComponent("Specimen backup.aar")
  try BackupArchive.write(database, photos: photos, to: out)
  return out
}

@Suite struct RestoreTests {
  @Test func aWrongCodeADamagedFileAndANewerAppsFileAreRefusedWithNothingReplaced() throws {
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try phoneFolder(root, kg: [80, 81])
    let before = try rows(folder)
    func refused(_ refusal: Restore.Refusal, _ check: () throws -> Restore.Checked) {
      #expect(throws: refusal) { try check() }
    }

    // A cloud backup with the wrong key (a mistyped recovery code).
    let key = SymmetricKey(size: .bits256)
    let sealed = try BackupCrypto.seal(BackupArchive.snapshot(filled()), key: key)
    refused(.wrongCode) { try Restore.check(sealed: sealed, key: SymmetricKey(size: .bits256)) }
    // Damaged: a changed byte in the sealed file, a cut-off archive, a file that isn't one.
    var changed = sealed
    changed[changed.count - 30] ^= 1
    refused(.wrongCode) { try Restore.check(sealed: changed, key: key) }
    refused(.notABackup) { try Restore.check(sealed: BackupCrypto.seal(Data("not a database".utf8), key: key), key: key) }
    let file = try archive(filled(), in: root)
    let bytes = try Data(contentsOf: file)
    let cut = root.appendingPathComponent("cut.aar")
    try bytes.prefix(bytes.count / 2).write(to: cut)
    refused(.notABackup) { try Restore.check(archive: cut) }
    let photo = root.appendingPathComponent("photo.jpg")
    try Data([0xff, 0xd8, 0xff, 0xd9]).write(to: photo)
    refused(.notABackup) { try Restore.check(archive: photo) }
    // A database page damaged inside an intact archive.
    let damaged = try filled()
    let damagedFile = root.appendingPathComponent("damaged.sqlite")
    try BackupArchive.copyDatabase(damaged, to: damagedFile)
    var pages = try Data(contentsOf: damagedFile)
    for i in 4096..<min(pages.count, 4096 * 3) { pages[i] = 0x5a }
    refused(.notABackup) { try Restore.check(sealed: BackupCrypto.seal(pages, key: key), key: key) }

    // A newer app's file: a database change this app doesn't know.
    let newer = try filled()
    try newer.writer.write { try $0.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('99 from a newer app')") }
    refused(.newerApp) { try Restore.check(archive: archive(newer, in: root)) }
    refused(.newerApp) { try Restore.check(sealed: BackupCrypto.seal(BackupArchive.snapshot(newer), key: key), key: key) }

    #expect(try rows(folder) == before)
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(Restore.keptName).path))
  }

  @Test func aRestoreEqualsItsBackupAndKeepsWhatWasThere() throws {
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try phoneFolder(root, kg: [90])
    let before = try rows(folder)
    let backup = try filled()

    // From a local backup file: the database and its photos.
    // Into the phone's open database (the app keeps it open).
    let phone = try LocalDatabase(userId: "00000000-0000-0000-0000-0000000000aa", writer: DatabasePool(path: folder.appendingPathComponent("health.sqlite").path))
    let checked = try Restore.check(archive: archive(backup, in: root))
    try Restore.install(checked, into: phone, folder: folder)
    checked.discard()
    #expect(try rows(folder) == everything(backup.writer))
    #expect(try rows(folder)["local_day_marks"]?.count == 1)
    #expect(try everything(DatabaseQueue(path: folder.appendingPathComponent(Restore.keptName).path)) == before)
    let photos = folder.appendingPathComponent("Photos")
    #expect(try String(contentsOf: photos.appendingPathComponent("theirs/side/b.jpg"), encoding: .utf8) == "theirs")
    #expect(try String(contentsOf: photos.appendingPathComponent("mine/front/a.jpg"), encoding: .utf8) == "mine/front/a.jpg")
    // The phone's app opens it with its rows' own id.
    let opened = try DatabasePool(path: folder.appendingPathComponent("health.sqlite").path)
    #expect(try LocalDatabase.owner(opened, proposed: "00000000-0000-0000-0000-0000000000bb") == "00000000-0000-0000-0000-000000000001")
    try opened.close()

    // From the cloud: the database alone, sealed.
    let key = SymmetricKey(size: .bits256)
    try backup.addWeight(kg: 77.7, day: "2026-11-23")
    let cloud = try Restore.check(sealed: BackupCrypto.seal(BackupArchive.snapshot(backup), key: key), key: key)
    try Restore.install(cloud, into: phone, folder: folder)
    cloud.discard()
    var restored = try everything(phone.writer)
    var expected = try everything(backup.writer)
    // The owner the phone's app wrote on opening the file restored before.
    restored["local_meta"] = nil
    expected["local_meta"] = nil
    #expect(restored == expected)
    try phone.close()
  }

  @Test func aRestoreThatCantWriteReplacesNothing() throws {
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try phoneFolder(root, kg: [90])
    let before = try rows(folder)
    // The photos can't be written: a file where the photo folder should be.
    let photos = folder.appendingPathComponent(PhotoFiles.folderName)
    try FileManager.default.removeItem(at: photos)
    try Data("in the way".utf8).write(to: photos)
    let phone = try LocalDatabase(userId: "00000000-0000-0000-0000-0000000000aa", writer: DatabasePool(path: folder.appendingPathComponent("health.sqlite").path))
    let checked = try Restore.check(archive: archive(filled(), in: root))
    defer { checked.discard() }
    #expect(throws: (any Error).self) { try Restore.install(checked, into: phone, folder: folder) }
    #expect(try everything(phone.writer) == before)
    try phone.close()
  }

  @Test func anOlderAppsBackupIsBroughtUpToDate() throws {
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let old = root.appendingPathComponent("old.sqlite")
    let all = LocalDatabase.migrator.migrations
    let queue = try DatabaseQueue(path: old.path)
    try LocalDatabase.migrator.migrate(queue, upTo: all[all.count - 2])
    try queue.write { try $0.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('test', 'old')") }
    try queue.close()
    let key = SymmetricKey(size: .bits256)
    let checked = try Restore.check(sealed: BackupCrypto.seal(Data(contentsOf: old), key: key), key: key)
    defer { checked.discard() }
    let applied = try DatabaseQueue(path: checked.database.path).read { try LocalDatabase.migrator.appliedMigrations($0) }
    #expect(applied == all)
  }

  @Test func aDatabaseKeepsWhoseRowsItHas() throws {
    // Rows from before step 4 (or a restored file): their id, kept.
    let database = try memoryDatabase()
    try database.addWeight(kg: 80, day: "2026-11-20")
    #expect(try LocalDatabase.owner(database.writer, proposed: "new") == "00000000-0000-0000-0000-000000000001")
    #expect(try LocalDatabase.owner(database.writer, proposed: "other") == "00000000-0000-0000-0000-000000000001")
    // An empty database: the proposed id (the account's, or a new one without an account), kept.
    let empty = try LocalDatabase(userId: "x", writer: DatabaseQueue())
    #expect(try LocalDatabase.owner(empty.writer, proposed: "made") == "made")
    #expect(try LocalDatabase.owner(empty.writer, proposed: "later") == "made")
  }
}

@Suite struct SignInHoldTests {
  @Test func nothingIsUploadedUntilThePhoneBacksUpToTheAccount() async throws {
    let database = try filled()
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = BackupStore(file: root.appendingPathComponent("status.json"))
    let server = FakeServer(store: store)
    let key = SymmetricKey(size: .bits256)
    func run() async -> CloudResult {
      await CloudBackup.run(database, account: account, key: key, build: "A", store: store, transport: server.transport, uploads: root)
    }

    // Signed in, the question not answered yet: held, nothing sent.
    #expect(await run() == .held)
    // Backing up to another account (signed in to a second one): held too.
    store.update { $0.own("someone-else") }
    store.update { $0.cloudAt = Date(timeIntervalSince1970: 1) }
    #expect(await run() == .held)
    #expect(server.calls.isEmpty)
    // Answered: this account's backup starts afresh, the other's state forgotten.
    store.update { $0.own(account) }
    #expect(store.read().cloudAt == nil)
    #expect(await run() == .done)
    #expect(server.calls == ["copy", "upload"])
    // A late confirmation for the other account doesn't count here.
    let at = store.read().cloudAt
    CloudBackup.confirmed(CloudUpload(userId: "someone-else", takenAt: Date(), build: "A", hash: "x", file: "f"), store: store)
    #expect(store.read().cloudAt == at)
  }
}

@Suite struct DeleteAllTests {
  @Test func deleteAllRemovesEveryItem() async throws {
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let base = root.appendingPathComponent("Application Support", isDirectory: true)
    let caches = root.appendingPathComponent("Caches", isDirectory: true)
    let folder = try phoneFolder(base, kg: [80])
    let items = [
      "Phone/health.sqlite", "Phone/Photos/mine/front/a.jpg", "Phone/Pre-change copies/2026-11-22 10.00.00.sqlite",
      "Phone/Before restore.sqlite", "Phone/Backup status.json", "Users/de300000-0000-4000-8000-000000000000/health.sqlite",
    ].map { base.appendingPathComponent($0) } + [caches.appendingPathComponent("Backup uploads/x.sealed")]
    for item in items where !FileManager.default.fileExists(atPath: item.path) {
      try FileManager.default.createDirectory(at: item.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("x".utf8).write(to: item)
    }
    let other = base.appendingPathComponent("Something else")
    try Data("stays".utf8).write(to: other)
    var keychain = false
    let server = Counter()

    let outcome = await DeleteAll.run(server: { server.add() }) {
      DeleteAll.phone(base: base, caches: caches) { keychain = true }
    }
    #expect(outcome == .done)
    #expect(server.value == 1)
    for item in items { #expect(!FileManager.default.fileExists(atPath: item.path), "\(item.lastPathComponent)") }
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    #expect(keychain)
    #expect(FileManager.default.fileExists(atPath: other.path))
  }

  @Test func aFailureKeepsThePhonesDataAndSaysOnlyWhatsKnown() async throws {
    for (error, outcome) in [
      (DeleteAll.NotSent(reason: .offline) as Error, DeleteAll.Outcome.failed(.offline)),
      (DeleteAll.NotSent(reason: .refused), .failed(.refused)),
      (CloudHTTPError(status: 500), .unfinished), (URLError(.timedOut), .unfinished),
    ] {
      var phone = false
      #expect(await DeleteAll.run(server: { throw error }) { phone = true; return [] } == outcome)
      #expect(!phone)
    }
    #expect(BackupStatus.couldntDelete(.offline) == "Couldn't delete: no connection. Nothing was deleted.")
    #expect(BackupStatus.couldntDelete(.keepFailed) == "Couldn't delete: this phone couldn't keep its sign-in. Nothing was deleted.")
    #expect(BackupStatus.couldntFinishDeleting == "Couldn't finish deleting: the server didn't answer. Try again.")
    #expect(BackupStatus.deleteSignInAgain == "Couldn't finish deleting: sign in again, then delete all your data.")
    // Without an account there's no server part: the phone's alone.
    var phone = false
    #expect(await DeleteAll.run(server: nil) { phone = true; return [] } == .done)
    #expect(phone)
  }

  /// Retries until done; an account already gone counts as done (a request the
  /// phone stopped waiting for finished on the server).
  @Test func theServersPartIsSentUntilItsDone() async throws {
    // Fails twice, then works: 3 sends, 2 waits.
    let sends = Counter(), waits = Counter()
    try await DeleteAll.untilDone(
      send: {
        sends.add()
        if sends.value < 3 { throw CloudHTTPError(status: 500) }
      }, accountGone: { false }, wait: { _ in waits.add() })
    #expect((sends.value, waits.value) == (3, 2))

    // Timed out, then the account turns out gone: done without another send.
    let once = Counter()
    try await DeleteAll.untilDone(send: { once.add(); throw URLError(.timedOut) }, accountGone: { true }, wait: { _ in })
    #expect(once.value == 1)

    // Never left the phone on the first try: NotSent, the account not looked up.
    let looked = Counter()
    await #expect(throws: DeleteAll.NotSent(reason: .offline)) {
      try await DeleteAll.untilDone(
        send: { throw URLError(.notConnectedToInternet) }, accountGone: { looked.add(); return false }, wait: { _ in })
    }
    #expect(looked.value == 0)

    // Offline after a try that was sent: not NotSent (it may have started); 3 sends.
    let mixed = Counter()
    await #expect(throws: URLError.self) {
      try await DeleteAll.untilDone(
        send: {
          mixed.add()
          throw mixed.value == 1 ? URLError(.timedOut) : URLError(.notConnectedToInternet)
        }, accountGone: { false }, wait: { _ in })
    }
    #expect(mixed.value == 3)

    // A delete sent on an earlier tap: never-sent now isn't "nothing deleted".
    await #expect(throws: URLError.self) {
      try await DeleteAll.untilDone(
        sentBefore: true, send: { throw URLError(.notConnectedToInternet) }, accountGone: { false }, wait: { _ in })
    }
  }

  /// The sign-in token couldn't be renewed (supabase-swift's one refusal for
  /// a deleted account and an ended session alike).
  @Test func aTokenThatCantBeRenewed() async throws {
    struct AuthRefused: Error {}
    let asked = Counter()
    // Nothing kept (none sent from this phone): nothing was deleted, offline or refused; the server not asked.
    await #expect(throws: DeleteAll.NotSent(reason: .offline)) {
      try await DeleteAll.afterTokenFailure(URLError(.notConnectedToInternet), kept: nil) { _ in asked.add(); return true }
    }
    await #expect(throws: DeleteAll.NotSent(reason: .refused)) {
      try await DeleteAll.afterTokenFailure(AuthRefused(), kept: nil) { _ in asked.add(); return true }
    }
    // Kept: the server says. Gone → done, asked with the kept token.
    var token: String?
    try await DeleteAll.afterTokenFailure(AuthRefused(), kept: "kept") {
      token = $0
      return true
    }
    #expect(token == "kept")
    // Still there → sign in again.
    await #expect(throws: DeleteAll.SignInAgain()) { try await DeleteAll.afterTokenFailure(AuthRefused(), kept: "kept") { _ in false } }
    // No answer (offline, a 500, a 401) → unfinished, never done.
    await #expect(throws: AuthRefused.self) { try await DeleteAll.afterTokenFailure(AuthRefused(), kept: "kept") { _ in nil } }
    // An offline renewal: the server can't be asked either → unfinished.
    await #expect(throws: URLError.self) {
      try await DeleteAll.afterTokenFailure(URLError(.timedOut), kept: "kept") { _ in asked.add(); return true }
    }
    #expect(asked.value == 0)
    // Through `run`: what the row then says.
    for (answer, outcome) in [(true as Bool?, DeleteAll.Outcome.done), (false, .signInAgain), (nil, .unfinished)] {
      var phone = false
      let result = await DeleteAll.run(server: {
        try await DeleteAll.afterTokenFailure(AuthRefused(), kept: "kept") { _ in answer }
      }) { phone = true; return [] }
      #expect(result == outcome)
      #expect(phone == (outcome == .done))
    }
  }

  /// A folder the phone part can't remove is reported (4a); the rest still go.
  @Test func aFolderThatStaysIsReported() async throws {
    let root = try temporary()
    let base = root.appendingPathComponent("Application Support", isDirectory: true)
    let caches = root.appendingPathComponent("Caches", isDirectory: true)
    let locked = base.appendingPathComponent("Phone/Photos", isDirectory: true)
    let upload = caches.appendingPathComponent("Backup uploads/x.sealed")
    let fm = FileManager.default
    for dir in [locked, upload.deletingLastPathComponent()] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
    try Data("x".utf8).write(to: locked.appendingPathComponent("a.jpg"))
    try Data("x".utf8).write(to: upload)
    // A read-only folder: its file can't be removed, so neither can the folders above it.
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer {
      try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
      try? fm.removeItem(at: root)
    }
    var keychain = false
    let outcome = await DeleteAll.run(server: {}) { DeleteAll.phone(base: base, caches: caches) { keychain = true } }
    #expect(outcome == .filesStayed)
    #expect(DeleteAll.phone(base: base, caches: caches) {} == [base.appendingPathComponent("Phone", isDirectory: true)])
    #expect(!fm.fileExists(atPath: upload.path))
    #expect(keychain)
    #expect(
      BackupStatus.deleteFilesStayed
        == "Your account and cloud backup are deleted, but some files stayed on this phone. Delete the app to remove them.")
  }
}

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var n = 0
  var value: Int { lock.withLock { n } }
  func add() { lock.withLock { n += 1 } }
}
