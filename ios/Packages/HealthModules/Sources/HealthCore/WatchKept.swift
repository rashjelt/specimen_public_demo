// What the Watch keeps besides the snapshot (its file `workouts.json`, the
// Watch app's WatchStore), and how that file is read back
// (docs/audit-save-failures-plan.md step 5, finding 5): each workout and
// send state on its own, so one a newer Watch app wrote in a shape this one
// can't decode is left out and the rest kept. A file with a part left out
// is kept aside, whole, before the next save would write over it; a file
// that can't be read at all (locked before the first unlock, a disk error)
// stops saves for that run, since an empty list saved over it would lose
// every workout in it.
import Foundation

public struct WatchKept: Sendable, Equatable, Codable {
  /// The running workout.
  public var workout: WatchWorkout?
  /// Finished workouts the phone hasn't taken yet (they count as last time).
  public var unsent: [WatchWorkout]
  /// The latest copy of each workout the phone hasn't confirmed: running,
  /// finished or deleted. Sent again until the phone holds all of it.
  public var pending: [String: WatchWorkout]
  public var sendStates: [String: SendState]

  public init(
    workout: WatchWorkout? = nil, unsent: [WatchWorkout] = [], pending: [String: WatchWorkout] = [:],
    sendStates: [String: SendState] = [:]
  ) {
    self.workout = workout
    self.unsent = unsent
    self.pending = pending
    self.sendStates = sendStates
  }
}

/// The Watch's file as read at the app's start.
public struct WatchKeptRead: Sendable, Equatable {
  /// Every part that could be decoded.
  public var kept: WatchKept
  /// The file as read, to be written aside before the next save: a part of
  /// it couldn't be decoded.
  public var aside: Data?
  /// The file is there but couldn't be read: no save this run.
  public var blocked: Bool

  public init(kept: WatchKept, aside: Data?, blocked: Bool) {
    self.kept = kept
    self.aside = aside
    self.blocked = blocked
  }

  /// The Watch's grey line (answer 7a): "A workout on the Watch couldn't be
  /// read. Its file is kept."
  public var unreadable: Bool { aside != nil || blocked }
}

extension WatchKept {
  /// Each workout and send state decoded on its own. `complete`: nothing
  /// was left out. A list missing from the file is empty (an older shape);
  /// a file that isn't the kept object at all is empty and not complete.
  public static func decode(_ data: Data) -> (kept: WatchKept, complete: Bool) {
    guard let raw = try? WatchLinkPayload.decode(Raw.self, data) else { return (WatchKept(), false) }
    let unsent = raw.unsent ?? []
    let pending = raw.pending ?? [:]
    let states = raw.sendStates ?? [:]
    let kept = WatchKept(
      workout: raw.workout?.value, unsent: unsent.compactMap(\.value), pending: pending.compactMapValues(\.value),
      sendStates: states.compactMapValues(\.value))
    let complete =
      (raw.workout == nil || raw.workout?.value != nil) && kept.unsent.count == unsent.count
      && kept.pending.count == pending.count && kept.sendStates.count == states.count
    return (kept, complete)
  }

  /// The file's read: a missing file is nothing kept; one that can't be read
  /// blocks saves; one with a part left out goes aside before the next save.
  public static func read(_ file: Result<Data, Error>) -> WatchKeptRead {
    switch file {
    case .failure(let error):
      return WatchKeptRead(kept: WatchKept(), aside: nil, blocked: !isMissing(error))
    case .success(let data):
      let (kept, complete) = decode(data)
      return WatchKeptRead(kept: kept, aside: complete ? nil : data, blocked: false)
    }
  }

  /// `workouts-unreadable-<time>.json` (UTC, to the second); a second file
  /// in the same second gets -2, -3, …, so none is ever written over.
  public static func asideName(at time: Date, attempt: Int) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withYear, .withMonth, .withDay, .withTime, .withTimeZone]
    let suffix = attempt == 0 ? "" : "-\(attempt + 1)"
    return "workouts-unreadable-\(f.string(from: time))\(suffix).json"
  }

  private static func isMissing(_ error: Error) -> Bool {
    let e = error as NSError
    if e.domain == NSCocoaErrorDomain && e.code == CocoaError.fileReadNoSuchFile.rawValue { return true }
    return e.domain == NSPOSIXErrorDomain && e.code == Int(ENOENT)
  }

  /// The file's shape with each part decoded on its own.
  private struct Raw: Decodable {
    var workout: Part<WatchWorkout>?
    var unsent: [Part<WatchWorkout>]?
    var pending: [String: Part<WatchWorkout>]?
    var sendStates: [String: Part<SendState>]?
  }

  /// One part: nil when it couldn't be decoded.
  private struct Part<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
  }
}
