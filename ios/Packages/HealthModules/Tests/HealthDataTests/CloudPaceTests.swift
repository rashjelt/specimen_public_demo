// When the cloud backup runs (HealthCore/CloudPace.swift), against counting
// stubs for the copy and the seal: an unchanged database is neither copied
// nor sealed, a copy whose hash is the cloud file's isn't sealed, a change
// inside the gap waits (on screen) or is handed off for after it (leaving),
// a change after the gap uploads, and a failure is still tried again at once,
// also one the background session reports later.
import CryptoKit
import Foundation
import HealthCore
import Testing

@testable import HealthData

/// The copy and the seal, counted.
final class CountingWork: @unchecked Sendable {
  private let lock = NSLock()
  private(set) var snapshots = 0
  private(set) var seals = 0

  var work: CloudWork {
    CloudWork(
      snapshot: { database in
        self.lock.withLock { self.snapshots += 1 }
        return try CloudWork.real.snapshot(database)
      },
      seal: { data, key in
        self.lock.withLock { self.seals += 1 }
        return try CloudWork.real.seal(data, key)
      })
  }
}

/// The server: uploads now and uploads handed off for later.
final class PacedServer: @unchecked Sendable {
  private let lock = NSLock()
  private(set) var uploads: [CloudUpload] = []
  private(set) var later: [CloudUpload] = []
  var uploadError: Error?

  var transport: CloudTransport {
    CloudTransport(
      copyBeforeUpdate: {},
      upload: { _, upload in
        if let e = self.lock.withLock({ self.uploadError }) { throw e }
        self.lock.withLock { self.uploads.append(upload) }
        return 200
      },
      later: { file, upload in
        #expect(FileManager.default.fileExists(atPath: file.path))
        self.lock.withLock { self.later.append(upload) }
      })
  }
}

@Suite struct CloudPaceTests {
  let t0 = Date(timeIntervalSince1970: 1_800_000_000)
  let gap = BackupStatus.cloudGap

  struct Setup {
    let database: LocalDatabase
    let store: BackupStore
    let server = PacedServer()
    let counts = CountingWork()
    let root: URL
    let key = SymmetricKey(size: .bits256)

    func run(_ trigger: CloudTrigger, _ now: Date) async -> CloudResult {
      await CloudBackup.run(
        database, account: account, key: key, build: "A", store: store, transport: server.transport, trigger: trigger, now: now,
        uploads: root, work: counts.work)
    }
  }

  func setup() throws -> Setup {
    let root = try temporary()
    let store = BackupStore(file: root.appendingPathComponent("status.json"))
    store.update { $0.own(account) }
    return Setup(database: try filled(), store: store, root: root)
  }

  @Test func anUnchangedDatabaseIsNeitherCopiedNorSealed() async throws {
    let s = try setup()
    defer { try? FileManager.default.removeItem(at: s.root) }
    #expect(await s.run(.timer, t0) == .done)
    #expect((s.counts.snapshots, s.counts.seals) == (1, 1))

    // No write since: nothing at all, leaving or on screen, inside the gap or after it.
    #expect(await s.run(.leaving, t0 + 60) == .unchanged)
    #expect(await s.run(.timer, t0 + gap + 60) == .unchanged)
    #expect(await s.run(.leaving, t0 + 2 * gap) == .unchanged)
    #expect((s.counts.snapshots, s.counts.seals) == (1, 1))
    #expect(s.server.uploads.count == 1 && s.server.later.isEmpty)

    // A commit that leaves the data as it was: copied and hashed, never sealed.
    try await s.database.writer.write { try $0.execute(sql: "UPDATE body_weights SET kg = kg") }
    #expect(await s.run(.leaving, t0 + 2 * gap) == .unchanged)
    #expect((s.counts.snapshots, s.counts.seals) == (2, 1))
    // That copy's mark is kept: the next leave does nothing again.
    #expect(await s.run(.leaving, t0 + 2 * gap + 60) == .unchanged)
    #expect(s.counts.snapshots == 2)

    // What every open writes: the Oura fetch's stamp, and its documents
    // again unchanged. No row counted: nothing at all (the stamp goes up
    // with the next real change).
    let sleep: OuraRecord = ["id": .string("s1"), "day": .string("2026-11-22"), "score": .number(80)]
    try s.database.storeOuraDocuments(OuraDocuments.documents("sleep", [sleep]), now: t0)
    #expect(await s.run(.leaving, t0 + 3 * gap) == .done)  // the document is new
    let stored = s.database.changes.mark
    try s.database.noteOuraFetch(now: t0 + 4 * gap)
    try s.database.storeOuraDocuments(OuraDocuments.documents("sleep", [sleep]), now: t0 + 4 * gap)
    #expect(s.database.changes.mark == stored)
    #expect(await s.run(.leaving, t0 + 4 * gap) == .unchanged)
    #expect((s.counts.snapshots, s.counts.seals) == (3, 2))
  }

  @Test func aChangeInsideTheGapWaits() async throws {
    let s = try setup()
    defer { try? FileManager.default.removeItem(at: s.root) }
    #expect(await s.run(.timer, t0) == .done)
    try s.database.addWeight(kg: 79.1, day: "2026-11-23")

    // On screen: no copy, tried again when the gap ends.
    #expect(await s.run(.timer, t0 + 600) == .waiting(t0 + gap))
    #expect((s.counts.snapshots, s.counts.seals) == (1, 1))
    #expect(s.server.uploads.count == 1)

    // Leaving: sealed now and handed off to start once the gap ends, so a
    // long break doesn't leave the write out; not counted until the server answers.
    #expect(await s.run(.leaving, t0 + 900) == .sent)
    #expect(s.server.uploads.count == 1)
    #expect(s.server.later.map(\.notBefore) == [t0 + gap])
    #expect(s.server.later.first?.takenAt == t0 + 900)
    #expect(s.store.read().cloudAt == t0)
    // Back and away again without a write: nothing.
    #expect(await s.run(.leaving, t0 + 1000) == .unchanged)
    #expect(s.server.later.count == 1 && s.counts.seals == 2)

    // Another write and leave before it starts: a newer copy in its place, same start.
    try s.database.addWeight(kg: 79.15, day: "2026-11-24")
    #expect(await s.run(.leaving, t0 + 1200) == .sent)
    #expect(s.server.later.map(\.notBefore) == [t0 + gap, t0 + gap])

    // The server takes it: counted then.
    CloudBackup.answered(s.server.later[1], status: 200, error: nil, store: s.store)
    #expect(s.store.read().cloudAt == t0 + 1200 && s.store.read().cloudFailure == nil)

    // The gap counts from when that upload started, not from its copy: a
    // write and leave just after it waits for the next gap.
    try s.database.addWeight(kg: 79.05, day: "2026-11-25")
    #expect(await s.run(.leaving, t0 + gap + 100) == .sent)
    #expect(s.server.later.last?.notBefore == t0 + 2 * gap)
    #expect(s.server.uploads.count == 1)
  }

  @Test func aChangeAfterTheGapUploads() async throws {
    let s = try setup()
    defer { try? FileManager.default.removeItem(at: s.root) }
    #expect(await s.run(.timer, t0) == .done)
    try s.database.addWeight(kg: 79.2, day: "2026-11-23")
    #expect(await s.run(.timer, t0 + gap) == .done)
    #expect(s.server.uploads.map(\.takenAt) == [t0, t0 + gap])
    try s.database.addWeight(kg: 79.3, day: "2026-11-24")
    #expect(await s.run(.leaving, t0 + 2 * gap + 1) == .done)
    #expect(s.server.uploads.count == 3 && s.server.later.isEmpty)
    #expect(s.store.read().cloudAt == t0 + 2 * gap + 1)
  }

  @Test func aFailureIsStillTriedAgainAtOnce() async throws {
    let s = try setup()
    defer { try? FileManager.default.removeItem(at: s.root) }
    #expect(await s.run(.timer, t0) == .done)
    try s.database.addWeight(kg: 79.4, day: "2026-11-23")

    // Try again inside the gap: uploads now; offline, it fails and shows.
    s.server.uploadError = URLError(.notConnectedToInternet)
    #expect(await s.run(.asked, t0 + 60) == .failed(.offline))
    #expect(s.store.read().cloudFailure?.reason == .offline)
    // The retry a minute later is inside the gap, but not held by it.
    s.server.uploadError = nil
    #expect(await s.run(.timer, t0 + 120) == .done)
    #expect(s.store.read().cloudAt == t0 + 120 && s.store.read().cloudFailure == nil)

    // A handed-off upload that fails later: shown, and tried again even
    // though no write came since (its mark was kept at hand-off).
    try s.database.addWeight(kg: 79.5, day: "2026-11-24")
    #expect(await s.run(.leaving, t0 + 180) == .sent)
    let handed = try #require(s.server.later.last)
    CloudBackup.answered(handed, status: 0, error: URLError(.timedOut), store: s.store, now: t0 + 200)
    #expect(s.store.read().cloudFailure == BackupStatus.Failure(reason: .offline, since: t0 + 200))
    #expect(s.store.read().cloudAt == t0 + 120)
    #expect(await s.run(.timer, t0 + 240) == .done)
    #expect(s.store.read().cloudAt == t0 + 240 && s.store.read().cloudFailure == nil)

    // A late answer for a copy older than the cloud file's doesn't count;
    // a cancel (a newer copy replaced it, or Delete all) is neither saved
    // nor a failure; a refusal for a newer one is a failure.
    CloudBackup.answered(handed, status: 403, error: nil, store: s.store, now: t0 + 300)
    #expect(s.store.read().cloudFailure == nil)
    let newer = CloudUpload(userId: account, takenAt: t0 + 400, build: "A", hash: "h", file: "f", notBefore: t0 + gap)
    CloudBackup.answered(newer, status: 0, error: URLError(.cancelled), store: s.store, now: t0 + 420)
    #expect(s.store.read().cloudFailure == nil && s.store.read().cloudAt == t0 + 240)
    CloudBackup.answered(newer, status: 403, error: nil, store: s.store, now: t0 + 480)
    #expect(s.store.read().cloudFailure?.reason == .refused && s.store.read().cloudAt == t0 + 240)
  }
}
