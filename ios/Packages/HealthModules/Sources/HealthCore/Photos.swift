// Progress photos (step 8b): pose names, crop and resize
// sizes, storage paths, the photo-day schedule with Tomorrow and Skip, and
// Compare's default pair. Checked against the answers in
// ios/Fixtures/web-logic.json → photos.
import Foundation

public enum Photos {
  public static let defaultPoses = ["front", "side", "face_front", "face_side"]
  /// The photo bucket (private; the first folder is the user's id).
  public static let bucket = "progress-photos"

  static let labels = ["front": "Front", "side": "Side", "back": "Back", "face_front": "Face front", "face_side": "Face side"]

  /// "face_front" → "Face front"; unknown keys are capitalised.
  public static func poseLabel(_ key: String) -> String {
    if let l = labels[key] { return l }
    let s = key.replacingOccurrences(of: "_", with: " ")
    guard let first = s.first else { return s }
    return first.uppercased() + s.dropFirst()
  }

  /// A typed pose name → its storage-safe key ("Side (left)" → "side_left").
  public static func poseKey(_ name: String) -> String {
    let plain = String(
      String.UnicodeScalarView(
        name.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }))
    var out = ""
    var gap = false
    for scalar in plain.unicodeScalars {
      if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
        out.unicodeScalars.append(scalar)
        gap = false
      } else if !gap {
        out += "_"
        gap = true
      }
    }
    if out.hasPrefix("_") { out.removeFirst() }
    if out.hasSuffix("_") { out.removeLast() }
    return String(out.prefix(40))
  }

  public struct Size: Equatable, Sendable {
    public let w: Int
    public let h: Int
  }

  public struct Crop: Equatable, Sendable {
    public let sx, sy, sw, sh: Int
  }

  /// (w, h) scaled down to fit `max` on the long side, never up.
  public static func fitWithin(_ w: Int, _ h: Int, _ max: Int) -> Size {
    let s = min(1, Double(max) / Double(Swift.max(w, h)))
    return Size(w: Int(jsRound(Double(w) * s)), h: Int(jsRound(Double(h) * s)))
  }

  /// The centred crop of a frame to `aspect` (width / height).
  public static func centerCrop(_ w: Int, _ h: Int, aspect: Double = 3.0 / 4.0) -> Crop {
    if Double(w) / Double(h) > aspect {
      let sw = Int(jsRound(Double(h) * aspect))
      return Crop(sx: Int(jsRound(Double(w - sw) / 2)), sy: 0, sw: sw, sh: h)
    }
    let sh = Int(jsRound(Double(w) / aspect))
    return Crop(sx: 0, sy: Int(jsRound(Double(h - sh) / 2)), sw: w, sh: sh)
  }

  /// Storage paths in the user's own folder (the bucket's policies need it).
  public static func paths(userId: String, pose: String, takenAt: String, rand: String) -> (path: String, thumbPath: String) {
    var stamp = takenAt.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "")
    if let r = stamp.range(of: #"\.\d+Z$"#, options: .regularExpression) { stamp.replaceSubrange(r, with: "Z") }
    let key = poseKey(pose)
    let base = "\(userId)/\(key.isEmpty ? "pose" : key)/\(stamp)-\(rand)"
    return ("\(base).jpg", "\(base)_thumb.jpg")
  }

  // MARK: - The photo-day schedule

  public enum Frequency: String, CaseIterable, Sendable, Codable {
    case biweekly, weekly, twice

    public var label: String {
      switch self {
      case .biweekly: "Every 2 weeks"
      case .weekly: "Once a week"
      case .twice: "Twice a week"
      }
    }
  }

  /// `weekday` (ISO 1–7), `second` for twice a week; every 2 weeks counts
  /// from `start` (the Monday of a photo week).
  public struct Schedule: Equatable, Sendable {
    public let frequency: Frequency
    public let weekday: Int
    public let second: Int
    public let start: String

    public init(frequency: Frequency, weekday: Int, second: Int, start: String) {
      self.frequency = frequency
      self.weekday = weekday
      self.second = second
      self.start = start
    }

    /// The settings row's columns; every 2 weeks without a start counts from 5.1.2026.
    public init(weekday: Int, frequency: Frequency, second: Int, cycleStart: String?) {
      self.init(frequency: frequency, weekday: weekday, second: second, start: cycleStart ?? "2026-01-05")
    }
  }

  /// The photo day moved later: `from` the day it was due, `to` where it went.
  public struct Postpone: Equatable, Sendable, Codable {
    public let from: String
    public let to: String

    public init(from: String, to: String) {
      self.from = from
      self.to = to
    }
  }

  public static func isPhotoDay(_ day: String, _ s: Schedule) -> Bool {
    let wd = FoodDay.weekdayIndex(day) + 1
    switch s.frequency {
    case .twice: return wd == s.weekday || wd == s.second
    case .weekly: return wd == s.weekday
    case .biweekly:
      guard wd == s.weekday else { return false }
      return (abs(WeightTrend.daysBetween(FoodDay.weekStart(s.start), FoodDay.weekStart(day))) / 7) % 2 == 0
    }
  }

  /// The latest photo day on or before `day`.
  public static func previousPhotoDay(_ day: String, _ s: Schedule) -> String {
    var d = day
    while !isPhotoDay(d, s) { d = FoodDay.addDays(d, -1) }
    return d
  }

  /// The first photo day after `day`.
  public static func nextPhotoDay(_ day: String, _ s: Schedule) -> String {
    var d = FoodDay.addDays(day, 1)
    while !isPhotoDay(d, s) { d = FoodDay.addDays(d, 1) }
    return d
  }

  /// Does the Monday–Sunday week from `monday` hold a photo day?
  public static func hasPhotoDay(inWeek monday: String, _ s: Schedule) -> Bool {
    nextPhotoDay(FoodDay.addDays(monday, -1), s) <= FoodDay.addDays(monday, 6)
  }

  /// Days the photo day has been due (0 = today), or nil when not due. A
  /// photo taken on or after the due day ends it; a postponed one counts
  /// from `to` until the photo day after `from`.
  public static func due(lastPhotoDay: String?, today: String, _ s: Schedule, postponed: Postpone? = nil) -> Int? {
    if let p = active(today, s, postponed) {
      if let last = lastPhotoDay, last >= p.from { return nil }
      if today < p.to { return nil }
      return WeightTrend.daysBetween(p.to, today)
    }
    let dueDay = previousPhotoDay(today, s)
    if let last = lastPhotoDay, last >= dueDay { return nil }
    return WeightTrend.daysBetween(dueDay, today)
  }

  static func active(_ today: String, _ s: Schedule, _ p: Postpone?) -> Postpone? {
    guard let p, today >= p.from, today < nextPhotoDay(p.from, s) else { return nil }
    return p
  }

  /// Tomorrow: the due photo day moves to the next day. Nil when nothing
  /// is due, or when tomorrow would reach the next photo day.
  public static func postpone(lastPhotoDay: String?, today: String, _ s: Schedule, postponed: Postpone?) -> Postpone? {
    guard let late = due(lastPhotoDay: lastPhotoDay, today: today, s, postponed: postponed) else { return nil }
    let from = active(today, s, postponed)?.from ?? FoodDay.addDays(today, -late)
    let to = FoodDay.addDays(today, 1)
    return to < nextPhotoDay(from, s) ? Postpone(from: from, to: to) : nil
  }

  /// Skip: nothing is due until the next photo day. Nil when nothing is due.
  public static func skip(lastPhotoDay: String?, today: String, _ s: Schedule, postponed: Postpone?) -> Postpone? {
    guard let late = due(lastPhotoDay: lastPhotoDay, today: today, s, postponed: postponed) else { return nil }
    let from = active(today, s, postponed)?.from ?? FoodDay.addDays(today, -late)
    return Postpone(from: from, to: nextPhotoDay(from, s))
  }

  /// The photo-day reminder (step 8b2, phone only): the days from `today`
  /// on which a photo is due that very day, the first `count` within
  /// `within` days. Tomorrow and Skip move it with the photo day; a day whose
  /// photo is already taken, or a day the photo is only late on, gets none.
  public static func reminderDays(
    lastPhotoDay: String?, today: String, _ s: Schedule, postponed: Postpone?, count: Int = 10, within: Int = 120
  ) -> [String] {
    var out: [String] = []
    var d = today
    for _ in 0..<within where out.count < count {
      if due(lastPhotoDay: lastPhotoDay, today: d, s, postponed: postponed) == 0 { out.append(d) }
      d = FoodDay.addDays(d, 1)
    }
    return out
  }

  // MARK: - A photo day's weight

  /// Days each side of a photo day whose weigh-ins can count: the user's
  /// own choice (UI critique answer 8, 2026-11-27), not a research figure.
  public static let dayWeightDays = 3

  /// The weight shown by a photo day (Photos and Compare): the weigh-in on
  /// the day, plus as many from each side as the side with fewer has within
  /// `dayWeightDays`, nearest the day first, averaged plainly. Both sides
  /// equal keeps it centred on the day, so a run of gain or loss doesn't
  /// pull it one way. `points` are one per day, oldest first
  /// (`WeightTrend.dailyWeights`); nil with nothing to average.
  public static func dayWeight(_ points: [TrendPoint], on day: String) -> Double? {
    let from = FoodDay.addDays(day, -dayWeightDays)
    let to = FoodDay.addDays(day, dayWeightDays)
    // The points are sorted by day key, so a binary search finds the window.
    var lo = 0
    var hi = points.count
    while lo < hi {
      let mid = (lo + hi) / 2
      if points[mid].date < from { lo = mid + 1 } else { hi = mid }
    }
    var before: [Double] = []
    var after: [Double] = []
    var onDay: [Double] = []
    var i = lo
    while i < points.count, points[i].date <= to {
      let p = points[i]
      if p.date < day { before.append(p.kg) } else if p.date == day { onDay.append(p.kg) } else { after.append(p.kg) }
      i += 1
    }
    let n = min(before.count, after.count)
    let picked = onDay + before.suffix(n) + after.prefix(n)
    guard !picked.isEmpty else { return nil }
    return picked.reduce(0, +) / Double(picked.count)
  }

  /// Compare's default for one pose: the first photo against the latest.
  public static func defaultPair<T>(_ photos: [T], day: (T) -> String) -> (before: T, after: T)? {
    guard photos.count >= 2 else { return nil }
    let sorted = photos.enumerated().sorted { a, b in
      let (da, db) = (day(a.element), day(b.element))
      return da == db ? a.offset < b.offset : da < db
    }.map(\.element)
    return (sorted[0], sorted[sorted.count - 1])
  }
}
