// Progress photos on the phone. Reads from the local database: the photos,
// Settings → Progress photos (with the database's defaults when there is no
// row) and Today's photo day. Writes: savePhoto (its files already in the
// phone's copies), deletePhoto, savePhotoSettings and postponePhotoDay
// (Tomorrow / Skip, saved as photo_day_from/to). Photos are never sent from
// the phone.
import Foundation
import GRDB
import HealthCore

public struct ProgressPhoto: Sendable, Equatable, Hashable, Identifiable {
  public let id: String
  public let takenAt: Date?
  /// The calendar day it was taken.
  public let day: String
  public let pose: String
  /// Storage paths in the private bucket.
  public let path: String
  public let thumbPath: String
  public let width: Int
  public let height: Int
}

public struct PhotoSettings: Sendable, Equatable {
  public let poses: [String]
  /// ISO 1–7.
  public let reminderWeekday: Int
  /// "HH:MM": the phone's notification.
  public let reminderTime: String
  public let frequency: Photos.Frequency
  public let secondWeekday: Int
  /// Every 2 weeks: the Monday of a photo week (nil = from 5.1.2026).
  public let cycleStart: String?
  /// The photo day moved later (Tomorrow / Skip).
  public let postponed: Photos.Postpone?
  /// Settings → Progress photos → Show Progress photos (profile.show_photos):
  /// off hides them on Body and Today and sets no reminder; the photos stay.
  public let shown: Bool

  public init(
    poses: [String], reminderWeekday: Int, reminderTime: String, frequency: Photos.Frequency, secondWeekday: Int, cycleStart: String?,
    postponed: Photos.Postpone?, shown: Bool = true
  ) {
    self.poses = poses
    self.reminderWeekday = reminderWeekday
    self.reminderTime = reminderTime
    self.frequency = frequency
    self.secondWeekday = secondWeekday
    self.cycleStart = cycleStart
    self.postponed = postponed
    self.shown = shown
  }

  /// No settings row yet: the database's defaults.
  public static let defaults = PhotoSettings(
    poses: Photos.defaultPoses, reminderWeekday: 1, reminderTime: "08:00", frequency: .weekly, secondWeekday: 4, cycleStart: nil,
    postponed: nil)

  public var schedule: Photos.Schedule {
    Photos.Schedule(weekday: reminderWeekday, frequency: frequency, second: secondWeekday, cycleStart: cycleStart)
  }
}

/// Body → Progress photos and Compare.
public struct PhotosHome: Sendable, Equatable {
  /// Newest first.
  public let photos: [ProgressPhoto]
  public let settings: PhotoSettings
  /// The weight trend per day (Compare's kg).
  public let trend: [TrendPoint]

  /// The settings' poses, then any other pose that has photos.
  public var allPoses: [String] {
    var out = settings.poses
    for p in photos where !out.contains(p.pose) { out.append(p.pose) }
    return out
  }
}

/// What the photo-day notification needs; changes when the settings, a
/// moved day or the latest photo do.
public struct PhotoReminderInputs: Sendable, Equatable {
  public let settings: PhotoSettings
  public let lastPhotoDay: String?

  /// The next days a notification is set for, from `today`; none while
  /// progress photos are switched off.
  public func days(today: String, count: Int = 10) -> [String] {
    guard settings.shown else { return [] }
    return Photos.reminderDays(lastPhotoDay: lastPhotoDay, today: today, settings.schedule, postponed: settings.postponed, count: count)
  }

  /// The reminder time as hour and minute (08:00 if it can't be read).
  public var time: (hour: Int, minute: Int) {
    let parts = settings.reminderTime.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return (8, 0) }
    return (parts[0], parts[1])
  }
}

/// Today's "Progress photo day" card.
public struct PhotoDayDue: Sendable, Equatable {
  /// Days late (0 = today).
  public let late: Int
  /// Tomorrow is offered (it would not reach the next photo day).
  public let canPostpone: Bool
}

extension Readouts {
  public func photos() -> Values<PhotosHome> {
    observeValue { db in
      PhotosHome(photos: try Self.progressPhotos(db), settings: try Self.photoSettings(db), trend: try Self.weightPoints(db))
    }
  }

  public func photoSettings() -> Values<PhotoSettings> {
    observeValue { db in try Self.photoSettings(db) }
  }

  public func photoReminder() -> Values<PhotoReminderInputs> {
    observeValue { db in PhotoReminderInputs(settings: try Self.photoSettings(db), lastPhotoDay: try Self.lastPhotoDay(db)) }
  }

  /// What to have on the phone before it's asked for: every thumbnail, the
  /// latest full photo of each pose (Compare's "after", the camera's ghost),
  /// then every other original (local-first plan step 2: once, for the
  /// local backup file).
  public func photoPreload() throws -> [String] {
    try database.writer.read { db in
      let photos = try Self.progressPhotos(db)
      var latest: [String: String] = [:]
      for p in photos where latest[p.pose] == nil { latest[p.pose] = p.path }
      let first = Set(latest.values)
      return photos.map(\.thumbPath) + latest.values.sorted() + photos.map(\.path).filter { !first.contains($0) }
    }
  }

  static func progressPhotos(_ db: Database) throws -> [ProgressPhoto] {
    try Row.fetchAll(db, sql: "SELECT * FROM progress_photos ORDER BY taken_at DESC, id").map { r in
      ProgressPhoto(
        id: r["id"], takenAt: (r["taken_at"] as String?).flatMap(Timestamp.parse), day: r["day"], pose: r["pose"], path: r["path"],
        thumbPath: r["thumb_path"], width: r["width"], height: r["height"])
    }
  }

  static func photoSettings(_ db: Database) throws -> PhotoSettings {
    let r = try Row.fetchOne(db, sql: "SELECT * FROM photo_settings LIMIT 1")
    let poses = (r?["poses"] as String?).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) }
    let from: String? = r?["photo_day_from"]
    let to: String? = r?["photo_day_to"]
    let shown = try Bool.fetchOne(db, sql: "SELECT show_photos FROM profile LIMIT 1") ?? true
    return PhotoSettings(
      poses: poses ?? Photos.defaultPoses, reminderWeekday: r?["reminder_weekday"] ?? 1, reminderTime: r?["reminder_time"] ?? "08:00",
      frequency: (r?["frequency"] as String?).flatMap(Photos.Frequency.init(rawValue:)) ?? .weekly,
      secondWeekday: r?["second_weekday"] ?? 4, cycleStart: r?["cycle_start"],
      postponed: from.flatMap { f in to.map { Photos.Postpone(from: f, to: $0) } },
      shown: shown)
  }

  /// The latest day with a photo.
  static func lastPhotoDay(_ db: Database) throws -> String? {
    try String.fetchOne(db, sql: "SELECT MAX(day) FROM progress_photos")
  }

  /// Today's photo day card: nil when nothing is due or
  /// progress photos are switched off.
  static func photoDay(_ db: Database, today: String) throws -> PhotoDayDue? {
    let settings = try photoSettings(db)
    guard settings.shown else { return nil }
    let last = try lastPhotoDay(db)
    guard let late = Photos.due(lastPhotoDay: last, today: today, settings.schedule, postponed: settings.postponed) else {
      return nil
    }
    let tomorrow = Photos.postpone(lastPhotoDay: last, today: today, settings.schedule, postponed: settings.postponed)
    return PhotoDayDue(late: late, canPostpone: tomorrow != nil)
  }

  /// The weekly review's photo row: nil when the week had no photo day (or
  /// progress photos are switched off), else whether a photo was taken that week.
  static func reviewPhotos(_ db: Database, monday: String) throws -> Bool? {
    let settings = try photoSettings(db)
    guard settings.shown, Photos.hasPhotoDay(inWeek: monday, settings.schedule) else { return nil }
    return try Bool.fetchOne(
      db, sql: "SELECT EXISTS (SELECT 1 FROM progress_photos WHERE day BETWEEN ? AND ?)",
      arguments: [monday, FoodDay.addDays(monday, 6)]) ?? false
  }
}

// MARK: - Writes

extension LocalDatabase {
  /// Body → Progress photos: the row goes. Returns its two paths (for the
  /// phone's copies of the images).
  @discardableResult
  public func deletePhoto(id: String, now: Date = Date()) throws -> [String] {
    try writer.write { db in
      guard let row = try Row.fetchOne(db, sql: "SELECT path, thumb_path FROM progress_photos WHERE id = ?", arguments: [id]) else {
        return []
      }
      try db.execute(sql: "DELETE FROM progress_photos WHERE id = ?", arguments: [id])
      return [row["path"], row["thumb_path"]]
    }
  }

  /// Settings → Progress photos, with its checks and texts. Poses are
  /// kept as storage-safe keys, at most 12, at least one.
  /// `reminderTime` ("HH:MM", the notification's) is kept as it is when nil.
  public func savePhotoSettings(
    poses: [String], weekday: Int, frequency: Photos.Frequency, secondWeekday: Int, cycleStart: String?, reminderTime: String? = nil,
    now: Date = Date()
  ) throws {
    var keys: [String] = []
    for p in poses.map(Photos.poseKey) where !p.isEmpty && !keys.contains(p) { keys.append(p) }
    keys = Array(keys.prefix(12))
    if keys.isEmpty { throw InputError(description: "Keep at least one pose") }
    guard (1...7).contains(weekday), (1...7).contains(secondWeekday) else { throw InputError(description: "Bad weekday") }
    if frequency == .twice && secondWeekday == weekday { throw InputError(description: "Pick two different days") }
    if let cycleStart, FoodDay.weekdayIndex(cycleStart) != 0 { throw InputError(description: "Bad start week") }
    if let reminderTime, reminderTime.range(of: #"^[0-2]\d:[0-5]\d$"#, options: .regularExpression) == nil {
      throw InputError(description: "Bad time")
    }
    let userId = userId
    try writer.write { db in
      let time = try reminderTime ?? String.fetchOne(db, sql: "SELECT reminder_time FROM photo_settings LIMIT 1") ?? "08:00"
      try Self.photoSettingsWrite(db, userId: userId, now: now) { db, stamp in
        let poses = String(decoding: try JSONSerialization.data(withJSONObject: keys), as: UTF8.self)
        try db.execute(
          sql: """
            UPDATE photo_settings SET poses = ?, reminder_weekday = ?, reminder_time = ?, frequency = ?, second_weekday = ?,
              cycle_start = ?, updated_at = ? WHERE user_id = ?
            """, arguments: [poses, weekday, time, frequency.rawValue, secondWeekday, cycleStart, stamp, userId])
      }
    }
  }

  /// New storage paths for a photo of `pose` (Photos.paths with six random
  /// letters and digits).
  public func newPhotoPaths(pose: String, takenAt: Date) -> (path: String, thumbPath: String) {
    let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    let rand = String((0..<6).map { _ in chars.randomElement()! })
    return Photos.paths(userId: userId, pose: pose, takenAt: Stored.iso(takenAt), rand: rand)
  }

  /// A photo taken or imported on the phone, whose two files are already in
  /// the phone's copies (PhotoFiles.store). Returns its id.
  @discardableResult
  public func savePhoto(
    pose: String, takenAt: Date, path: String, thumbPath: String, width: Int, height: Int, now: Date = Date()
  ) throws -> String {
    let key = Photos.poseKey(pose)
    if key.isEmpty { throw InputError(description: "Pick a pose") }
    guard (1...20_000).contains(width), (1...20_000).contains(height) else { throw InputError(description: "Bad size") }
    let id = UUID().uuidString.lowercased()
    let at = Stored.iso(takenAt)
    let userId = userId
    try writer.write { db in
      let stamp = Stored.iso(now)
      try db.execute(
        sql: """
          INSERT INTO progress_photos (id, user_id, taken_at, day, pose, path, thumb_path, width, height, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          """,
        arguments: [id, userId, at, FoodDay.dayKey(takenAt), key, path, thumbPath, width, height, stamp, stamp])
    }
    return id
  }

  /// Today's photo day: Tomorrow, or Skip (nothing due until the next
  /// photo day). False when nothing moved (not due, or Tomorrow would reach
  /// the next photo day).
  @discardableResult
  public func postponePhotoDay(today: String, skip: Bool, now: Date = Date()) throws -> Bool {
    let userId = userId
    return try writer.write { db in
      let settings = try Readouts.photoSettings(db)
      let last = try Readouts.lastPhotoDay(db)
      let move = skip ? Photos.skip : Photos.postpone
      guard let moved = move(last, today, settings.schedule, settings.postponed) else { return false }
      try Self.photoSettingsWrite(db, userId: userId, now: now) { db, stamp in
        try db.execute(
          sql: "UPDATE photo_settings SET photo_day_from = ?, photo_day_to = ?, updated_at = ? WHERE user_id = ?",
          arguments: [moved.from, moved.to, stamp, userId])
      }
      return true
    }
  }

  /// A photo_settings change; the row is made with the database's defaults
  /// when there is none yet.
  private static func photoSettingsWrite(
    _ db: Database, userId: String, now: Date, change: (Database, String) throws -> Void
  ) throws {
    let stamp = Stored.iso(now)
    try db.execute(
      sql: """
        INSERT OR IGNORE INTO photo_settings (
          user_id, poses, reminder_weekday, reminder_time, updated_at, photo_day_from, photo_day_to, frequency, second_weekday,
          cycle_start, change_xid)
        VALUES (?, ?, 1, '08:00', ?, NULL, NULL, 'weekly', 4, NULL, 0)
        """,
      arguments: [userId, String(decoding: try JSONSerialization.data(withJSONObject: Photos.defaultPoses), as: UTF8.self), stamp])
    try change(db, stamp)
  }
}
