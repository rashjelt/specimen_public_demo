// Backups out (local-first plan step 2), the parts a user can't see go
// wrong: the archive holds every table and photo as they were; a sealed
// backup opens only with its key (or its recovery code); a cloud backup
// counts only once the server confirmed it, and a failure shows and is
// tried again; the hidden copy comes once per new build, before its
// upload; a copy is kept before a database change; a folder that's gone
// fails. The server's side (policies, a cut-off upload) is in
// supabase/tests/rls/two-users.test.ts.
import CryptoKit
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

func temporary() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("backup-test-\(UUID().uuidString)", isDirectory: true)
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

/// A database with a few kinds of rows.
func filled() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.addWeight(kg: 80.25, day: "2026-11-20")
  try database.addWeight(kg: 79.9, day: "2026-11-21")
  try database.savePhotoSettings(poses: ["front", "side"], weekday: 1, frequency: .weekly, secondWeekday: 4, cycleStart: nil)
  // A phone-only table's row: backups and restore carry it too.
  try database.setDayMarks(
    from: "2026-11-19", to: "2026-11-19", food: true, substances: true, now: Timestamp.parse("2026-11-21T12:00:00Z")!)
  return database
}

/// Every table's rows, in order, as text.
func everything(_ reader: any DatabaseReader) throws -> [String: [String]] {
  try reader.read { db in
    let tables = try String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
    var out: [String: [String]] = [:]
    for t in tables {
      out[t] = try Row.fetchAll(db, sql: "SELECT * FROM \"\(t)\" ORDER BY rowid").map { "\($0)" }
    }
    return out
  }
}

/// The server, as the phone sees it: what it's asked, in order.
final class FakeServer: @unchecked Sendable {
  let lock = NSLock()
  var calls: [String] = []
  var copyError: Error?
  var uploadError: Error?
  var status = 200
  /// What the store said while the upload was on its way.
  var duringUpload: BackupStatus?
  let store: BackupStore

  init(store: BackupStore) { self.store = store }

  var transport: CloudTransport {
    CloudTransport(
      copyBeforeUpdate: {
        self.lock.withLock { self.calls.append("copy") }
        if let e = self.lock.withLock({ self.copyError }) { throw e }
      },
      upload: { file, _ in
        self.lock.withLock { self.calls.append("upload") }
        #expect(FileManager.default.fileExists(atPath: file.path))
        self.duringUpload = self.store.read()
        if let e = self.lock.withLock({ self.uploadError }) { throw e }
        return self.lock.withLock { self.status }
      })
  }
}

/// The signed-in account in these tests.
let account = "acc00000-0000-4000-8000-000000000001"

private let real = ProcessInfo.processInfo.environment

/// On the Mac, a real cloud file against a copy of the phone's database
/// (opt-in): HEALTH_BACKUP_FILE (the downloaded `backup`), HEALTH_BACKUP_CODE
/// (Settings → Backups → Recovery code), HEALTH_BACKUP_COMPARE (the copy taken
/// off the phone). Also how Claude opens a backup from the Mac.
@Suite struct CloudFileCheck {
  @Test(.enabled(if: real["HEALTH_BACKUP_FILE"] != nil))
  func theCloudFileOpensAndEqualsThePhonesDatabase() throws {
    let sealed = try Data(contentsOf: URL(fileURLWithPath: real["HEALTH_BACKUP_FILE"]!))
    let key = try #require(RecoveryCode.key(real["HEALTH_BACKUP_CODE"] ?? ""))
    let opened = try BackupCrypto.open(sealed, key: SymmetricKey(data: key))
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("health.sqlite")
    try opened.write(to: file)
    let cloud = try everything(DatabaseQueue(path: file.path))
    let phone = try everything(DatabaseQueue(path: real["HEALTH_BACKUP_COMPARE"]!))
    for table in Set(cloud.keys).union(phone.keys).sorted() {
      #expect(cloud[table] == phone[table], "\(table)")
    }
    print("cloud file: \(cloud.count) tables, \(cloud.values.map(\.count).reduce(0, +)) rows")
  }
}

@Suite struct BackupTests {
  @Test func theArchiveHoldsEveryTableAndPhotoAsTheyWere() throws {
    let database = try filled()
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let photos = root.appendingPathComponent("Photos/user/front", isDirectory: true)
    try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
    let jpeg = Data((0..<5000).map { UInt8($0 % 251) })
    try jpeg.write(to: photos.appendingPathComponent("a.jpg"))
    try Data([1, 2, 3]).write(to: photos.appendingPathComponent("a-thumb.jpg"))

    let file = root.appendingPathComponent("backup.aar")
    try BackupArchive.write(database, photos: root.appendingPathComponent("Photos"), to: file)
    let out = root.appendingPathComponent("out", isDirectory: true)
    try BackupArchive.extract(file, into: out)

    let copy = try DatabaseQueue(path: out.appendingPathComponent("health.sqlite").path)
    #expect(try everything(copy) == everything(database.writer))
    #expect(try everything(copy)["body_weights"]?.count == 2)
    #expect(try Data(contentsOf: out.appendingPathComponent("Photos/user/front/a.jpg")) == jpeg)
    #expect(try Data(contentsOf: out.appendingPathComponent("Photos/user/front/a-thumb.jpg")) == Data([1, 2, 3]))
  }

  @Test func aSealedBackupOpensOnlyWithItsKeyOrItsRecoveryCode() throws {
    let database = try filled()
    let snapshot = try BackupArchive.snapshot(database)
    let key = SymmetricKey(size: .bits256)
    let sealed = try BackupCrypto.seal(snapshot, key: key)
    #expect(try BackupCrypto.open(sealed, key: key) == snapshot)
    #expect(throws: (any Error).self) { try BackupCrypto.open(sealed, key: SymmetricKey(size: .bits256)) }
    var changed = sealed
    changed[changed.count - 20] ^= 1
    #expect(throws: (any Error).self) { try BackupCrypto.open(changed, key: key) }

    let code = RecoveryCode.code(BackupKey.bytes(key))
    let typed = SymmetricKey(data: RecoveryCode.key(code.lowercased())!)
    let opened = try BackupCrypto.open(sealed, key: typed)
    // The database inside is the phone's, table by table.
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("health.sqlite")
    try opened.write(to: file)
    #expect(try everything(DatabaseQueue(path: file.path)) == everything(database.writer))
  }

  @Test func aCloudBackupCountsOnlyOnceTheServerConfirmedIt() async throws {
    let database = try filled()
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = BackupStore(file: root.appendingPathComponent("status.json"))
    store.update { $0.own(account) }
    let server = FakeServer(store: store)
    let key = SymmetricKey(size: .bits256)
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func run(_ now: Date, build: String = "A") async -> CloudResult {
      await CloudBackup.run(database, account: account, key: key, build: build, store: store, transport: server.transport, now: now, uploads: root)
    }

    // Offline: not backed up, shown with its reason.
    server.uploadError = URLError(.notConnectedToInternet)
    #expect(await run(t0) == .failed(.offline))
    #expect(store.read().cloudAt == nil && store.read().cloudFailure?.reason == .offline)
    // A server error (5xx), then a refusal: still not backed up, since the first failure.
    server.uploadError = nil
    server.status = 503
    #expect(await run(t0 + 60) == .failed(.server))
    server.status = 403
    #expect(await run(t0 + 120) == .failed(.refused))
    #expect(store.read().cloudFailure == BackupStatus.Failure(reason: .refused, since: t0))
    #expect(store.read().cloudAt == nil)

    // Tried again: counted only after the answer, not while it's on its way.
    server.status = 200
    #expect(await run(t0 + 180) == .done)
    #expect(server.duringUpload?.cloudAt == nil)
    #expect(store.read().cloudAt == t0 + 180 && store.read().cloudFailure == nil)
    // Nothing new: no upload.
    let uploads = server.calls.filter { $0 == "upload" }.count
    #expect(await run(t0 + 240) == .unchanged)
    #expect(server.calls.filter { $0 == "upload" }.count == uploads)

    // A failed upload keeps the last good one as the backup.
    try database.addWeight(kg: 79.5, day: "2026-11-22")
    server.uploadError = URLError(.networkConnectionLost)
    #expect(await run(t0 + 300) == .failed(.offline))
    #expect(store.read().cloudAt == t0 + 180)
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".sealed") }.isEmpty)

    // No key from the Keychain: a failure like any other, nothing sent.
    let sent = server.calls.count
    #expect(await CloudBackup.run(database, account: account, key: nil, build: "A", store: store, transport: server.transport, now: t0 + 360, uploads: root) == .failed(.writeFailed))
    #expect(server.calls.count == sent)
    #expect(store.read().cloudFailure?.reason == .writeFailed && store.read().cloudAt == t0 + 180)
  }

  @Test func theHiddenCopyIsMadeOncePerNewBuildBeforeItsUpload() async throws {
    let database = try filled()
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = BackupStore(file: root.appendingPathComponent("status.json"))
    store.update { $0.own(account) }
    let server = FakeServer(store: store)
    let key = SymmetricKey(size: .bits256)
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func change() throws {
      now += 60
      try database.addWeight(kg: 70 + now.timeIntervalSince1970.truncatingRemainder(dividingBy: 10), day: "2026-11-22")
    }
    func run(_ build: String) async -> CloudResult {
      await CloudBackup.run(database, account: account, key: key, build: build, store: store, transport: server.transport, now: now, uploads: root)
    }

    #expect(await run("A") == .done)
    #expect(server.calls == ["copy", "upload"])
    try change()
    #expect(await run("A") == .done)
    #expect(server.calls == ["copy", "upload", "upload"])

    // A new build: the copy first; if it fails, no upload, and it's tried again.
    try change()
    server.copyError = URLError(.notConnectedToInternet)
    #expect(await run("B") == .failed(.offline))
    #expect(server.calls == ["copy", "upload", "upload", "copy"])
    server.copyError = nil
    #expect(await run("B") == .done)
    #expect(server.calls == ["copy", "upload", "upload", "copy", "copy", "upload"])
    // An upload that fails after the copy doesn't copy again (it would copy the new build's file).
    try change()
    server.uploadError = URLError(.timedOut)
    #expect(await run("C") == .failed(.offline))
    server.uploadError = nil
    #expect(await run("C") == .done)
    #expect(server.calls.suffix(3) == ["copy", "upload", "upload"])
  }

  @Test func aCopyIsKeptBeforeADatabaseChange() throws {
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let copies = root.appendingPathComponent("Pre-change copies", isDirectory: true)
    let path = root.appendingPathComponent("health.sqlite").path
    // The app's own migrations, the last one not yet run, with a row.
    let all = LocalDatabase.migrator.migrations
    var queue: DatabaseQueue? = try DatabaseQueue(path: path)
    try LocalDatabase.migrator.migrate(queue!, upTo: all[all.count - 2])
    try queue!.write { try $0.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('test', 'before')") }
    try queue!.close()
    queue = nil

    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let database = try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: DatabaseQueue(path: path), copies: copies)
    let names = try FileManager.default.contentsOfDirectory(atPath: copies.path)
    #expect(names.count == 1)
    let copy = try DatabaseQueue(path: copies.appendingPathComponent(names[0]).path)
    let applied = try copy.read { try LocalDatabase.migrator.appliedMigrations($0) }
    #expect(applied == Array(all.dropLast()))
    #expect(try copy.read { try String.fetchOne($0, sql: "SELECT value FROM local_meta WHERE key = 'test'") } == "before")
    try copy.close()
    try database.close()

    // Up to date: no copy. A new database: no copy either.
    _ = try LocalDatabase(userId: "00000000-0000-0000-0000-000000000001", writer: DatabaseQueue(path: path), copies: copies)
    _ = try LocalDatabase(
      userId: "00000000-0000-0000-0000-000000000001", writer: DatabaseQueue(path: root.appendingPathComponent("new.sqlite").path),
      copies: copies)
    #expect(try FileManager.default.contentsOfDirectory(atPath: copies.path).count == 1)

    // The newest 3 are kept.
    let writer = try DatabaseQueue(path: path)
    for i in 1...4 { try LocalDatabase.copyBeforeChange(writer, into: copies, now: now + Double(i) * 86400) }
    let kept = try FileManager.default.contentsOfDirectory(atPath: copies.path).sorted()
    #expect(kept == ["2027-01-17 08.00.00.sqlite", "2027-01-18 08.00.00.sqlite", "2027-01-19 08.00.00.sqlite"])
  }

  @Test func theLocalFileIsWrittenAndAGoneOrMovedFolderFails() throws {
    let database = try filled()
    let root = try temporary()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = BackupStore(file: root.appendingPathComponent("status.json"))
    let folder = root.appendingPathComponent("Picked", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    let picked = try LocalBackupFile.bookmark(folder)
    #expect(LocalBackupFile.run(database, photos: nil, store: store, appName: "Specimen", picked: picked, now: t0) == .done)
    let file = folder.appendingPathComponent("Specimen backup.aar")
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(store.read().localAt == t0 && store.read().folder == picked)
    // Updated in place, from the kept folder.
    try database.addWeight(kg: 79, day: "2026-11-22")
    #expect(LocalBackupFile.run(database, photos: nil, store: store, appName: "Specimen", now: t0 + 60) == .done)
    let out = root.appendingPathComponent("out", isDirectory: true)
    try BackupArchive.extract(file, into: out)
    #expect(try everything(DatabaseQueue(path: out.appendingPathComponent("health.sqlite").path)) == everything(database.writer))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Specimen backup.aar"])

    // Moved: shown as gone (an automatic one on every tab), the last file's time kept.
    let moved = root.appendingPathComponent("Moved", isDirectory: true)
    try FileManager.default.moveItem(at: folder, to: moved)
    #expect(LocalBackupFile.run(database, photos: nil, store: store, appName: "Specimen", automatic: true, now: t0 + 120) == .folderGone)
    #expect(store.read().localAt == t0 + 60)
    #expect(store.read().tabLine(now: t0 + 130)?.hasSuffix("the backup folder is gone. Choose it again.") == true)
    // Deleted: gone too.
    try FileManager.default.removeItem(at: moved)
    #expect(LocalBackupFile.run(database, photos: nil, store: store, appName: "Specimen", now: t0 + 180) == .folderGone)
    #expect(store.read().localFailure?.since == t0 + 120)
    // Chosen again: works, and the failure is gone.
    let again = root.appendingPathComponent("Again", isDirectory: true)
    try FileManager.default.createDirectory(at: again, withIntermediateDirectories: true)
    #expect(
      LocalBackupFile.run(
        database, photos: nil, store: store, appName: "Specimen", picked: try LocalBackupFile.bookmark(again), now: t0 + 240) == .done)
    #expect(store.read().localFailure == nil && store.read().localAt == t0 + 240)
  }
}
