// When the cloud backup runs (docs/architecture.md "Backups, restore and
// delete all"): nothing when no row changed since the last good backup
// (HealthData's DatabaseChanges), and at most one upload start per gap. A leave inside the gap hands
// the upload to the background session to start once the gap is over, so a
// write made just before a long break still reaches the cloud.
import Foundation

/// The database's writes so far: `opened` is new each time the database
/// opens, so a mark from an earlier launch never matches (that launch's
/// writes are checked by the hash instead).
public struct ChangeMark: Codable, Equatable, Sendable {
  public var opened: String
  public var count: Int

  public init(opened: String, count: Int) {
    self.opened = opened
    self.count = count
  }
}

/// What asked for the backup.
public enum CloudTrigger: Sendable {
  /// Try again, or a test: no gap.
  case asked
  /// A minute after a save or a sync, while the app is on screen.
  case timer
  /// The app going to the background.
  case leaving
}

/// What the backup does now.
public enum CloudStep: Equatable, Sendable {
  /// No write since the last good backup.
  case nothing
  /// Inside the gap, on screen: run again at this time.
  case wait(Date)
  /// Copy, hash and (if changed) seal and upload now.
  case upload
  /// Inside the gap, leaving: copy, hash and (if changed) seal now; the
  /// upload starts no earlier than this time.
  case later(Date)
}

extension BackupStatus {
  /// The least time between the starts of two automatic cloud uploads. Not
  /// a science number: a cost cap (each upload is the whole database).
  /// [Claude · implementation] decisions.md 2026-12-08.
  public static let cloudGap: TimeInterval = 30 * 60

  /// A failure is tried again at once, as before the gap; Try again too.
  public func cloudStep(mark: ChangeMark?, trigger: CloudTrigger, now: Date) -> CloudStep {
    if cloudFailure == nil, let mark, mark == cloudMark { return .nothing }
    if cloudFailure != nil || trigger == .asked { return .upload }
    guard let start = cloudStartAt ?? cloudAt else { return .upload }
    let since = now.timeIntervalSince(start)
    // A hand-off still waiting to start: a newer copy takes its place, same
    // start. (A start further ahead than one gap is a clock change: ignored.)
    let next: Date
    if since < 0, -since < Self.cloudGap + 1 {
      next = start
    } else if (0..<Self.cloudGap).contains(since) {
      next = start.addingTimeInterval(Self.cloudGap)
    } else {
      return .upload
    }
    return trigger == .leaving ? .later(next) : .wait(next)
  }
}
