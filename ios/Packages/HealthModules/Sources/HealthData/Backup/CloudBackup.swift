// The cloud backup (docs/local-first-plan.md step 2): the database, sealed on
// the phone (BackupCrypto), uploaded over the account's one file in the
// private `backups` bucket. Photos never. Counted only once the server
// answers 2xx; a failed upload leaves the old file (Storage replaces it only
// when an upload completes). The first upload of a new build first copies
// the cloud file to the hidden `before-update` (3b).
import CryptoKit
import Foundation
import HealthCore

/// One upload, carried with it (the background session's task description),
/// so a finished upload is counted even when iOS woke the app for it.
public struct CloudUpload: Codable, Equatable, Sendable {
  public let userId: String
  /// When the database was copied.
  public let takenAt: Date
  public let build: String
  public let hash: String
  /// The sealed file's name in `CloudBackup.uploads`.
  public let file: String
  /// A leave inside the gap: the upload starts no earlier (CloudPace.swift).
  public var notBefore: Date? = nil
}

/// What the server does for a cloud backup (Storage in the app, a fake in tests).
public struct CloudTransport: Sendable {
  /// Copies the cloud file to `before-update`; nothing when there's no cloud file yet.
  public var copyBeforeUpdate: @Sendable () async throws -> Void
  /// Uploads the sealed file over the cloud file; the HTTP status.
  public var upload: @Sendable (_ file: URL, _ upload: CloudUpload) async throws -> Int
  /// When the cloud file was last written; nil when the account has none (step 4).
  public var latest: @Sendable () async throws -> Date?
  /// The sealed cloud file (step 4's restore).
  public var download: @Sendable () async throws -> Data
  /// Hands the sealed file to the background session to upload from
  /// `upload.notBefore` on; returns once handed over (the server's answer
  /// is counted by `CloudBackup.answered`).
  public var later: @Sendable (_ file: URL, _ upload: CloudUpload) async throws -> Void

  public init(
    copyBeforeUpdate: @escaping @Sendable () async throws -> Void,
    upload: @escaping @Sendable (_ file: URL, _ upload: CloudUpload) async throws -> Int,
    later: @escaping @Sendable (_ file: URL, _ upload: CloudUpload) async throws -> Void = { _, _ in
      throw CloudHTTPError(status: 501)
    },
    latest: @escaping @Sendable () async throws -> Date? = { nil },
    download: @escaping @Sendable () async throws -> Data = { throw CloudHTTPError(status: 404) }
  ) {
    self.copyBeforeUpdate = copyBeforeUpdate
    self.upload = upload
    self.later = later
    self.latest = latest
    self.download = download
  }
}

/// An answer that wasn't 2xx.
public struct CloudHTTPError: Error {
  public let status: Int
  public init(status: Int) { self.status = status }
}

public enum CloudResult: Equatable, Sendable {
  case done
  /// The cloud file already holds this database.
  case unchanged
  /// Signing in hasn't settled whose data this phone keeps (the sign-in
  /// question): nothing is uploaded.
  case held
  /// Inside the gap, on screen: try again at this time.
  case waiting(Date)
  /// Sealed and handed to the background session for after the gap;
  /// counted once the server answers.
  case sent
  case failed(BackupStatus.Reason)
}

/// The heavy steps, replaced by counting stubs in tests.
struct CloudWork: Sendable {
  var snapshot: @Sendable (LocalDatabase) throws -> Data
  var seal: @Sendable (Data, SymmetricKey) throws -> Data

  static let real = CloudWork(snapshot: { try BackupArchive.snapshot($0) }, seal: { try BackupCrypto.seal($0, key: $1) })
}

public enum CloudBackup {
  static let uploadsName = "Backup uploads"

  /// Where sealed files wait for their upload (deleted once it's done).
  static func uploads() throws -> URL {
    let base = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let folder = base.appendingPathComponent(uploadsName, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  /// One cloud backup: copy the database, skip it if the cloud file already
  /// holds it, make the hidden copy for a new build, seal, upload. No key
  /// (the Keychain couldn't give one): failed, shown like any other failure.
  /// `account`: the signed-in account; held until the phone backs up to it.
  public static func run(
    _ database: LocalDatabase, account: String, key: SymmetricKey?, build: String, store: BackupStore,
    transport: CloudTransport, trigger: CloudTrigger = .asked, now: Date = Date(), uploads: URL? = nil
  ) async -> CloudResult {
    await run(
      database, account: account, key: key, build: build, store: store, transport: transport, trigger: trigger, now: now,
      uploads: uploads, work: .real)
  }

  static func run(
    _ database: LocalDatabase, account: String, key: SymmetricKey?, build: String, store: BackupStore,
    transport: CloudTransport, trigger: CloudTrigger, now: Date, uploads: URL?, work: CloudWork
  ) async -> CloudResult {
    guard store.read().cloudOwner == account else { return .held }
    // Read before the copy: a write landing in between is in the copy or
    // after the mark, so at worst the next run hashes once more.
    let mark = database.changes.mark
    let notBefore: Date?
    switch store.read().cloudStep(mark: mark, trigger: trigger, now: now) {
    case .nothing: return .unchanged
    case .wait(let at): return .waiting(at)
    case .upload: notBefore = nil
    case .later(let at): notBefore = at
    }
    guard let key else { return fail(.writeFailed, store, now) }
    let snapshot: Data
    do {
      snapshot = try work.snapshot(database)
    } catch {
      return fail(.writeFailed, store, now)
    }
    let hash = SHA256.hash(data: snapshot).map { String(format: "%02x", $0) }.joined()
    let status = store.read()
    if status.cloudHash == hash, status.cloudBuild == build, status.cloudFailure == nil {
      store.update { $0.cloudMark = mark }
      return .unchanged
    }
    // Sealed only once the hash says the data changed.
    let sealed: Data
    do {
      sealed = try work.seal(snapshot, key)
    } catch {
      return fail(.writeFailed, store, now)
    }
    if status.cloudBuild != build, status.copiedForBuild != build {
      do {
        try await transport.copyBeforeUpdate()
        store.update { $0.copiedForBuild = build }
      } catch {
        return fail(reason(error), store, now)
      }
    }
    do {
      let folder = try uploads ?? Self.uploads()
      let name = "\(UUID().uuidString).sealed"
      let file = folder.appendingPathComponent(name)
      try sealed.write(to: file, options: .atomic)
      let upload = CloudUpload(userId: account, takenAt: now, build: build, hash: hash, file: name, notBefore: notBefore)
      if notBefore != nil {
        // Handed off: the background session uploads it after the gap and
        // deletes the file; `answered` counts its result.
        do {
          try await transport.later(file, upload)
        } catch {
          try? FileManager.default.removeItem(at: file)
          return fail(reason(error), store, now)
        }
        store.update {
          $0.cloudMark = mark
          $0.cloudStartAt = notBefore
        }
        return .sent
      }
      store.update { $0.cloudStartAt = now }
      let code: Int
      do {
        code = try await transport.upload(file, upload)
      } catch {
        try? FileManager.default.removeItem(at: file)
        return fail(reason(error), store, now)
      }
      try? FileManager.default.removeItem(at: file)
      guard (200..<300).contains(code) else { return fail(reason(CloudHTTPError(status: code)), store, now) }
      confirmed(upload, store: store)
      store.update { $0.cloudMark = mark }
      return .done
    } catch {
      return fail(.writeFailed, store, now)
    }
  }

  /// The server took the upload: the cloud file now holds that copy. A
  /// late answer for an older copy doesn't count over a newer one.
  public static func confirmed(_ upload: CloudUpload, store: BackupStore) {
    store.update { s in
      // An upload for an account this phone no longer backs up to.
      if s.cloudOwner != upload.userId { return }
      if let at = s.cloudAt, at > upload.takenAt { return }
      s.cloudAt = upload.takenAt
      s.cloudBuild = upload.build
      s.cloudHash = upload.hash
      s.cloudFailure = nil
    }
  }

  /// The background session's answer for an upload nobody waits for (one
  /// handed off for later, or one from before the app was closed): a
  /// success counts, a failure shows and is tried again; a cancel (replaced
  /// by a newer copy, or Delete all) is neither.
  public static func answered(_ upload: CloudUpload, status: Int, error: Error?, store: BackupStore, now: Date = Date()) {
    if (error as? URLError)?.code == .cancelled { return }
    if error == nil, (200..<300).contains(status) { return confirmed(upload, store: store) }
    let why = reason(error ?? CloudHTTPError(status: status))
    store.update { s in
      if s.cloudOwner != upload.userId { return }
      // The cloud file already holds this copy or a newer one.
      if let at = s.cloudAt, !(upload.takenAt > at) { return }
      s.cloudFailure = BackupStatus.failure(why, at: now, after: s.cloudFailure)
    }
  }

  private static func fail(_ why: BackupStatus.Reason, _ store: BackupStore, _ now: Date) -> CloudResult {
    store.update { $0.cloudFailure = BackupStatus.failure(why, at: now, after: $0.cloudFailure) }
    return .failed(why)
  }

  /// No connection, a server error (5xx) or a refusal (any other answer).
  static func reason(_ error: Error) -> BackupStatus.Reason {
    if error is URLError { return .offline }
    if let http = error as? CloudHTTPError { return (500..<600).contains(http.status) ? .server : .refused }
    return .server
  }
}

// MARK: - The background session

/// Uploads through a background URLSession, so one started as the app goes
/// away finishes without it. Such a session waits for a connection instead
/// of failing, so the transport checks the connection first, and a resource
/// timeout ends an upload that can't finish (tried again on the next save
/// or open). The timeout counts from the hand-off, not from the start date
/// (WWDC17 709), so it covers a whole gap before the 15 minutes an upload
/// gets.
public final class CloudUploads: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  public static let shared = CloudUploads()
  public static let identifier = "fi.rashjelt.health.backup"
  static let giveUpAfter: TimeInterval = BackupStatus.cloudGap + 15 * 60

  private let lock = NSLock()
  private var waiting: [Int: CheckedContinuation<Int, Error>] = [:]
  private var woken: CheckedContinuation<Void, Never>?
  private var made: URLSession?

  private var session: URLSession {
    lock.withLock {
      if let made { return made }
      let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
      config.isDiscretionary = false
      config.sessionSendsLaunchEvents = true
      config.timeoutIntervalForResource = Self.giveUpAfter
      let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
      made = session
      return session
    }
  }

  /// Uploads the file with the request; the HTTP status once it's done.
  func upload(_ request: URLRequest, file: URL, _ upload: CloudUpload) async throws -> Int {
    let description = String(decoding: try JSONEncoder().encode(upload), as: UTF8.self)
    let session = session
    await cancelLater(session)
    return try await withCheckedThrowingContinuation { c in
      let task = session.uploadTask(with: request, fromFile: file)
      task.taskDescription = description
      lock.withLock { waiting[task.taskIdentifier] = c }
      task.resume()
    }
  }

  /// Uploads the file from `upload.notBefore` on, without waiting for it;
  /// its answer goes to `CloudBackup.answered`.
  func later(_ request: URLRequest, file: URL, _ upload: CloudUpload) async throws {
    let description = String(decoding: try JSONEncoder().encode(upload), as: UTF8.self)
    let session = session
    await cancelLater(session)
    let task = session.uploadTask(with: request, fromFile: file)
    task.taskDescription = description
    task.earliestBeginDate = upload.notBefore
    task.resume()
  }

  /// An upload handed off for later holds an older copy than the one about
  /// to go: it goes first, so it can't land over the newer one.
  private func cancelLater(_ session: URLSession) async {
    for task in await session.allTasks {
      let upload = task.taskDescription.flatMap { try? JSONDecoder().decode(CloudUpload.self, from: Data($0.utf8)) }
      if upload?.notBefore != nil { task.cancel() }
    }
  }

  /// Delete all: every upload the session still holds is cancelled, also
  /// one started before the app was last closed (audit-delete-all, finding 5).
  public func cancelAll() async {
    for task in await session.allTasks { task.cancel() }
  }

  /// iOS woke the app for finished uploads: the session again, and its
  /// answers counted before the app goes back to sleep.
  public func wake() async {
    await withCheckedContinuation { c in
      lock.withLock { woken = c }
      _ = session
    }
  }

  public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
    let upload = task.taskDescription.flatMap { try? JSONDecoder().decode(CloudUpload.self, from: Data($0.utf8)) }
    let waiter = lock.withLock { waiting.removeValue(forKey: task.taskIdentifier) }
    if let upload {
      if let store = BackupStore.existing(userId: upload.userId) {
        if waiter == nil {
          // Nobody waits (handed off for later, or the app was closed meanwhile).
          CloudBackup.answered(upload, status: status, error: error, store: store)
        } else if error == nil, (200..<300).contains(status) {
          CloudBackup.confirmed(upload, store: store)
        }
      }
      if let folder = try? CloudBackup.uploads() { try? FileManager.default.removeItem(at: folder.appendingPathComponent(upload.file)) }
    }
    if let error { waiter?.resume(throwing: error) } else { waiter?.resume(returning: status) }
  }

  public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    let c = lock.withLock {
      let c = woken
      woken = nil
      return c
    }
    c?.resume()
  }
}
