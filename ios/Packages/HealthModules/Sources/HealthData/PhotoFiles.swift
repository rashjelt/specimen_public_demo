// The phone's progress photo files, kept by their storage path. A photo
// taken on the phone is stored here and never sent. Originals still on the
// server's private bucket are downloaded once through short-lived signed
// links (local-first plan step 2), for the local backup file. A path is
// never written twice (a new photo gets a new path), so a kept copy never
// goes stale. They live in the user's folder, which sign-out deletes, and
// are left out of iCloud backup with it.
import Foundation
import HealthCore

/// The one-time download of every photo file: how far, and why it stopped.
public struct PhotoDownload: Sendable, Equatable {
  public let done: Int
  public let total: Int
  public var failed: BackupStatus.Reason?

  public init(done: Int, total: Int, failed: BackupStatus.Reason? = nil) {
    self.done = done
    self.total = total
    self.failed = failed
  }
}

/// A count shared by parallel downloads.
private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var n: Int
  init(_ n: Int) { self.n = n }
  var value: Int { lock.withLock { n } }
  func add() -> Int {
    lock.withLock {
      n += 1
      return n
    }
  }
}

public actor PhotoFiles {
  /// nil in the demo: only the phone's own files.
  private let remote: SupabaseRemote?
  private let folder: URL
  private var loading: [String: Task<Void, Never>] = [:]

  public init(remote: SupabaseRemote?, userId: String) throws {
    self.remote = remote
    folder = try Self.folder(userId: userId)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  /// The folder with every photo file (the local backup file's photos).
  public nonisolated var root: URL { folder }

  static let folderName = "Photos"

  static func folder(userId: String) throws -> URL {
    try LocalDatabase.folder(for: userId, create: true).appendingPathComponent(folderName, isDirectory: true)
  }

  /// A photo made on the phone goes straight in under its path (shown
  /// without a download).
  public nonisolated func store(_ data: Data, path: String) throws {
    guard let url = location(path) else { throw InputError(description: "Bad photo path") }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }

  /// The phone's copy, if it has one.
  public nonisolated func file(_ path: String) -> URL? {
    guard let url = location(path), FileManager.default.fileExists(atPath: url.path) else { return nil }
    return url
  }

  /// The file, fetched first if the phone doesn't have it (nil offline).
  public func url(_ path: String) async -> URL? {
    if let f = file(path) { return f }
    await load([path])
    return file(path)
  }

  /// Fetches the files the phone doesn't have yet: one request for the
  /// links, then the downloads in parallel. A path already on its way is
  /// waited for, not fetched again.
  public func load(_ paths: [String]) async {
    guard !stopped else { return }
    let missing = Array(Set(paths.filter { file($0) == nil && location($0) != nil }))
    let waiting = missing.compactMap { loading[$0] }
    let new = missing.filter { loading[$0] == nil }
    if !new.isEmpty {
      let task = Task { _ = await fetch(new) }
      for p in new { loading[p] = task }
      await task.value
      for p in new { loading[p] = nil }
    }
    for t in waiting { await t.value }
  }

  private var stopped = false

  /// The session closing (Delete all): no new fetch starts, and the ones a
  /// screen started are cancelled and waited for, so none writes a file
  /// after the phone's folder is removed (audit-delete-all, finding 4).
  public func stop() async {
    stopped = true
    let running = Set(loading.values)
    for task in running { task.cancel() }
    for task in running { await task.value }
  }

  /// The phone's copies of a deleted photo go too.
  public func remove(_ paths: [String]) {
    for p in paths { if let url = location(p) { try? FileManager.default.removeItem(at: url) } }
  }

  /// Fetches the paths; how many arrived, and why the first that didn't failed.
  @discardableResult
  private func fetch(_ paths: [String], arrived: @Sendable @escaping () -> Void = {}) async -> BackupStatus.Reason? {
    var failure: BackupStatus.Reason?
    // The storage API signs up to 1000 paths per call; 100 keeps each answer small.
    for chunk in stride(from: 0, to: paths.count, by: 100).map({ Array(paths[$0..<min($0 + 100, paths.count)]) }) {
      guard let remote else { return .refused }
      let links: [String: URL]
      do {
        links = try await remote.signedURLs(chunk)
      } catch {
        return error is URLError ? .offline : .server
      }
      // A path the bucket doesn't have can't be fetched.
      if links.count < chunk.count { failure = failure ?? .refused }
      let failed = await withTaskGroup(of: BackupStatus.Reason?.self) { group in
        var running = 0
        var first: BackupStatus.Reason?
        for (path, link) in links {
          guard let target = location(path) else { continue }
          if running == 8 {
            if let r = await group.next(), let r { first = first ?? r }
            running -= 1
          }
          group.addTask {
            let r = await Self.download(link, to: target)
            if r == nil { arrived() }
            return r
          }
          running += 1
        }
        for await r in group { if let r { first = first ?? r } }
        return first
      }
      failure = failure ?? failed
    }
    return failure
  }

  /// Every path the phone doesn't have yet (the photo originals, once), with
  /// the count after each file; ends with why one failed, if one did.
  public func downloadAll(_ paths: [String], progress: @Sendable @escaping (PhotoDownload) -> Void) async -> PhotoDownload {
    let all = Array(Set(paths.filter { location($0) != nil }))
    let missing = all.filter { file($0) == nil }
    let counter = Counter(all.count - missing.count)
    let total = all.count
    progress(PhotoDownload(done: counter.value, total: total))
    if missing.isEmpty { return PhotoDownload(done: total, total: total) }
    let failure = await fetch(missing) {
      progress(PhotoDownload(done: counter.add(), total: total))
    }
    let done = all.filter { file($0) != nil }.count
    return PhotoDownload(done: done, total: total, failed: done < total ? (failure ?? .server) : nil)
  }

  private static func download(_ link: URL, to target: URL) async -> BackupStatus.Reason? {
    let answer: (URL, URLResponse)
    do {
      answer = try await URLSession.shared.download(from: link)
    } catch {
      return error is URLError ? .offline : .server
    }
    let status = (answer.1 as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 200 else { return (500..<600).contains(status) ? .server : .refused }
    let fm = FileManager.default
    // Cancelled (the session closing, Delete all): a folder made now would
    // come back after Delete all removed it (audit-delete-all, finding 4).
    guard !Task.isCancelled else { return .offline }
    try? fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? fm.removeItem(at: target)
    guard !Task.isCancelled else { return .offline }
    do {
      try fm.moveItem(at: answer.0, to: target)
    } catch {
      return .writeFailed
    }
    return nil
  }

  /// Where a storage path is kept; nil for a path that would leave the folder.
  private nonisolated func location(_ path: String) -> URL? { Self.location(path, in: folder) }

  static func location(_ path: String, in folder: URL) -> URL? {
    let parts = path.split(separator: "/").map(String.init)
    guard !parts.isEmpty, !parts.contains(where: { $0 == ".." || $0 == "." }) else { return nil }
    return parts.reduce(folder) { $0.appendingPathComponent($1) }
  }
}
