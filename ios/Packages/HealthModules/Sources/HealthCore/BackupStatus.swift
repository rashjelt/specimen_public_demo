// Where the backups stand (docs/local-first-plan.md step 2): the cloud
// backup and the local backup file, what failed and since when, and the texts
// Settings → Backups and the tabs' red line show. Kept on the phone as JSON
// (HealthData/Backup/BackupStore.swift), never inside the backup itself.
import Foundation

public struct BackupStatus: Codable, Equatable, Sendable {
  public enum Reason: String, Codable, Sendable {
    case offline, server, refused, folderGone, writeFailed
    /// Delete all only: the Keychain couldn't keep the token it's sent with.
    case keepFailed

    /// The words after the colon.
    public var text: String {
      switch self {
      case .offline: "no connection"
      case .server: "the server didn't answer"
      case .refused: "the server refused it"
      case .folderGone: "the backup folder is gone. Choose it again."
      case .writeFailed: "couldn't write the file."
      case .keepFailed: "this phone couldn't keep its sign-in"
      }
    }
  }

  /// The last attempts failed: why (the newest), and when the first of them was.
  public struct Failure: Codable, Equatable, Sendable {
    public var reason: Reason
    public var since: Date
    /// An automatic local backup (Daily, Weekly): shown on every tab too.
    public var automatic: Bool

    public init(reason: Reason, since: Date, automatic: Bool = false) {
      self.reason = reason
      self.since = since
      self.automatic = automatic
    }
  }

  public enum Schedule: String, Codable, CaseIterable, Sendable {
    case off, daily, weekly

    public var label: String {
      switch self {
      case .off: "Off"
      case .daily: "Daily"
      case .weekly: "Weekly"
      }
    }
  }

  // The cloud backup.
  /// When the database in the cloud file was copied, counted only once the server confirmed it.
  public var cloudAt: Date?
  /// The app build (the binary's own id) and contents (SHA-256) of that file.
  public var cloudBuild: String?
  public var cloudHash: String?
  /// The hidden `before-update` copy was made for this build.
  public var copiedForBuild: String?
  public var cloudFailure: Failure?
  /// The account whose cloud file this phone backs up to (step 4): set once
  /// signing in has settled whose data the phone keeps; nothing is uploaded
  /// before.
  public var cloudOwner: String?
  /// The database's writes when its copy was last found unchanged, uploaded
  /// or handed off for later (CloudPace.swift): the same mark again means
  /// nothing to back up.
  public var cloudMark: ChangeMark?
  /// When the last upload started, or will start (a hand-off's start): the gap counts from it.
  public var cloudStartAt: Date?

  /// This phone now backs up to `account`; another account's cloud state is
  /// forgotten (its file, build and hidden copy aren't this account's).
  public mutating func own(_ account: String) {
    if cloudOwner != account {
      cloudAt = nil
      cloudBuild = nil
      cloudHash = nil
      copiedForBuild = nil
      cloudFailure = nil
      cloudMark = nil
      cloudStartAt = nil
    }
    cloudOwner = account
  }

  // The local backup file.
  /// The folder picked in Files (a bookmark); nil until the first file.
  public var folder: Data?
  public var localAt: Date?
  public var localFailure: Failure?
  public var schedule: Schedule = .off

  public init() {}

  /// A failure that continues the run of failures before it (`since` kept).
  public static func failure(_ reason: Reason, at now: Date, after previous: Failure?, automatic: Bool = false) -> Failure {
    Failure(reason: reason, since: previous?.since ?? now, automatic: automatic)
  }

  /// "Update automatically": due when the app opens on a later day than the
  /// last file (Daily) or 7 days later (Weekly), counted in calendar days.
  public func localDue(now: Date) -> Bool {
    guard folder != nil, let localAt else { return false }
    switch schedule {
    case .off: return false
    case .daily: return FoodDay.dayKey(now) > FoodDay.dayKey(localAt)
    case .weekly: return FoodDay.dayKey(now) >= FoodDay.addDays(FoodDay.dayKey(localAt), 7)
    }
  }

  /// A cloud backup that hasn't worked for a day: the red line on every tab.
  public static let redAfter: TimeInterval = 24 * 3600

  /// The red line at the top of every tab, or nil: a day without a cloud
  /// backup, or a failed automatic local backup.
  public func tabLine(now: Date) -> String? {
    if let f = cloudFailure {
      let since = cloudAt ?? f.since
      if now.timeIntervalSince(since) > Self.redAfter { return Self.notSince(since, f.reason, now: now) }
    }
    if let f = localFailure, f.automatic { return Self.notSince(localAt ?? f.since, f.reason, now: now) }
    return nil
  }

  /// Settings → Backups' cloud line and whether it's red.
  public func cloudLine(now: Date) -> (text: String, failed: Bool) {
    if let f = cloudFailure {
      guard let cloudAt else { return ("Not backed up to the cloud yet: \(f.reason.text)", true) }
      return (Self.notSince(cloudAt, f.reason, now: now), true)
    }
    guard let cloudAt else { return ("Not backed up to the cloud yet", false) }
    return ("Backed up to the cloud: \(Self.when(cloudAt, now: now))", false)
  }

  /// Settings → Backups' red local line, or nil.
  public func localLine(now: Date) -> String? {
    guard let f = localFailure else { return nil }
    return Self.notSince(localAt ?? f.since, f.reason, now: now)
  }

  /// "Not backed up since 09:10: no connection" (today), "… since 21 Nov: …".
  static func notSince(_ date: Date, _ reason: Reason, now: Date) -> String {
    let today = FoodDay.dayKey(date) == FoodDay.dayKey(now)
    return "Not backed up since \(today ? Format.clock(date) : dayMonth(date)): \(reason.text)"
  }

  /// "10:32" today, else "21 Nov, 10:32".
  public static func when(_ date: Date, now: Date) -> String {
    FoodDay.dayKey(date) == FoodDay.dayKey(now) ? Format.clock(date) : "\(dayMonth(date)), \(Format.clock(date))"
  }

  /// "21 Nov, 10:32", whatever the day (the restore questions).
  public static func dated(_ date: Date) -> String { "\(dayMonth(date)), \(Format.clock(date))" }

  /// Restore from a file (text 11).
  public static func restoreQuestion(_ date: Date) -> String {
    "Replace everything on this phone with the backup from \(dated(date))? What's on the phone now is kept as a copy first."
  }

  /// Signing in to an account that has a backup, on a phone with data.
  public static func signInQuestion(_ date: Date) -> String {
    "This account has a backup from \(dated(date)). Use it on this phone (what's here now is kept as a copy), or keep this phone's data and back it up instead?"
  }

  /// Delete all my data when the request never reached the server: nothing was deleted.
  public static func couldntDelete(_ reason: Reason) -> String {
    "Couldn't delete: \(reason.text). Nothing was deleted."
  }

  /// Delete all my data when the server's part didn't finish after its
  /// retries (it may have started, so no "Nothing was deleted").
  public static let couldntFinishDeleting = "Couldn't finish deleting: the server didn't answer. Try again."

  /// Delete all my data when the sign-in ended and the server says the
  /// account is still there (audit-delete-all plan, 2a).
  public static let deleteSignInAgain = "Couldn't finish deleting: sign in again, then delete all your data."

  /// The first screen after a Delete all whose phone part left folders (4a).
  public static let deleteFilesStayed =
    "Your account and cloud backup are deleted, but some files stayed on this phone. Delete the app to remove them."

  /// The recovery code screen when the Keychain couldn't keep the typed key (6a).
  public static let codeNotKept = "This phone couldn't keep the recovery code, so nothing was replaced. Try again."

  private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

  /// "21 Nov" (the plan's texts), in the app's time zone.
  static func dayMonth(_ date: Date) -> String {
    let p = FoodDay.dayKey(date).split(separator: "-").compactMap { Int($0) }
    guard p.count == 3 else { return "" }
    return "\(p[2]) \(months[p[1] - 1])"
  }

  /// One-time downloads (the photo originals): "Downloading: 120 of 4 000".
  public static func downloading(done: Int, total: Int) -> String {
    "Downloading: \(Format.metric(Double(done))) of \(Format.metric(Double(total)))"
  }

  public static func downloadStopped(done: Int, total: Int, _ reason: Reason) -> String {
    "Downloading stopped at \(Format.metric(Double(done))) of \(Format.metric(Double(total))): \(reason.text)"
  }
}
