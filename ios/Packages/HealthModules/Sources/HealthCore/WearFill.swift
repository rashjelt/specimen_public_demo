// The ring's gaps (2026-11-18, decisions.md "Wear time"): Oura counts no
// activity while the ring is off, so each half hour it was off gets the
// usual activity for that half hour of the day (the last 28 days' fully
// worn half hours outside Train sessions); a Train session logged while it
// was off is counted from the log (`gymCorrection`), so its half hours
// aren't filled. A finished day worn under 80 % doesn't teach maintenance
// (`Energy.estimateMaintenance`). Checked on the stored Oura days
// (2026-11-18 and 2026-11-21): ring-off minutes carry 0 kcal, and an
// imported Watch workout's minutes are classed worn at the Watch's rate,
// so the fill counts nothing twice.
import Foundation

/// How long the ring was worn on a food day and what its gaps added.
public struct Wear: Sendable, Equatable {
  /// Minutes worn, and the minutes it could have been (the whole day, or
  /// today up to the ring's last sync).
  public var wornMinutes: Double
  public var minutes: Double
  /// Active kcal added for the half hours it was off.
  public var filledKcal: Double
  public init(wornMinutes: Double, minutes: Double, filledKcal: Double) {
    self.wornMinutes = wornMinutes
    self.minutes = minutes
    self.filledKcal = filledKcal
  }
  public var share: Double { minutes > 0 ? wornMinutes / minutes : 0 }
  /// Worn under `WearFill.minWorn` of the day.
  public var tooShort: Bool { share < WearFill.minWorn }
  /// Food → Goal's line on a past day worn under 80 % (wording 2026-11-18).
  public var note: String {
    let worn = jsRound(wornMinutes / 60)
    let all = jsRound(minutes / 60)
    return "Ring worn \(Format.metric(worn)) h of \(Format.metric(all)). The other \(Format.metric(all - worn)) h use your usual "
      + "activity for those hours (+\(Format.metric(filledKcal)) kcal), and this day isn't used for learning."
  }
}

public enum WearFill {
  public static let minWorn = 0.8  // science: decisions.md 2026-11-22
  public static let usualDays = 28  // science: decisions.md 2026-11-22
  /// A half hour of the day needs this many worn samples; below it, the
  /// usual for any half hour is used.
  public static let minSamples = 3  // science: decisions.md 2026-12-06
  static let halfHours = 48
  static let perSlot = 6  // 5-minute classes in a half hour
  static let classMin = 5.0

  /// One Oura day: its 5-minute classes from 04:00 ('0' = not worn), the
  /// half hours' active kcal, and for today when the ring last synced.
  public struct Day: Sendable, Equatable {
    public var day: String
    public var classes: String?
    public var nonWearS: Double?
    public var kcal: [Double]?
    public var through: String?
    public init(day: String, classes: String?, nonWearS: Double?, kcal: [Double]?, through: String? = nil) {
      self.day = day
      self.classes = classes
      self.nonWearS = nonWearS
      self.kcal = kcal
      self.through = through
    }
  }

  public struct Filled: Sendable, Equatable {
    public var wear: Wear
    /// The half hours with the gaps filled (nil without minute data).
    public var kcal: [Double]?
  }

  /// Per half hour: 5-minute classes known (up to `limit`) and worn.
  static func slots(_ classes: [UInt8], limit: Int) -> [(known: Int, worn: Int)] {
    var out = Array(repeating: (known: 0, worn: 0), count: halfHours)
    for (i, c) in classes.prefix(limit).enumerated() {
      let k = i / perSlot
      guard k < halfHours else { break }
      out[k].known += 1
      if c != UInt8(ascii: "0") { out[k].worn += 1 }
    }
    return out
  }

  /// The share of each half hour inside logged sessions (≥ 5 minutes, as
  /// `gymCorrection` counts them).
  public static func sessionCover(_ sessions: [GymSession], day: String, timeZone: TimeZone = FoodDay.timeZone) -> [Double] {
    var out = Array(repeating: 0.0, count: halfHours)
    for s in sessions where ActivityMinutes.minutesOf(s.start, s.end) >= ActivityMinutes.gymMinMinutes {
      let a = ActivityMinutes.minutesIntoDay(s.start, day: day, timeZone: timeZone)
      let b = ActivityMinutes.minutesIntoDay(s.end, day: day, timeZone: timeZone)
      for k in 0..<halfHours {
        let lo = ActivityMinutes.dayStart + ActivityMinutes.slot * Double(k)
        let o = min(lo + ActivityMinutes.slot, b) - max(lo, a)
        if o > 0 { out[k] = min(1, out[k] + o / ActivityMinutes.slot) }
      }
    }
    return out
  }

  /// A finished day the ring counted nothing for (2026-11-21, the user's rule: the
  /// same as 0 steps and 0 kcal): Oura sent no activity, or 0 of both, and
  /// no 5-minute classes. It's filled as a day the ring was off throughout.
  public static func offAllDay(steps: Double?, activeKcal: Double?, classes: String?) -> Bool {
    classes == nil && (steps ?? 0) == 0 && (activeKcal ?? 0) == 0
  }

  /// Days Oura sent nothing for, between its first and newest day and
  /// before `today` (a day after the newest may just not be synced yet).
  public static func missingDays(_ days: [String], today: String) -> [String] {
    let have = Set(days)
    guard var d = days.min(), let last = days.max() else { return [] }
    var out: [String] = []
    while d < last && d < today {
      if !have.contains(d) { out.append(d) }
      d = FoodDay.addDays(d, 1)
    }
    return out
  }

  /// A day of '0' classes and no activity: `fill` gives every half hour the usual.
  public static func offDay(_ day: String) -> Day {
    Day(
      day: day, classes: String(repeating: "0", count: halfHours * perSlot), nonWearS: nil,
      kcal: Array(repeating: 0, count: halfHours))
  }

  /// Every Oura day's wear and filled half hours. `sessions` by food day.
  /// The usual comes from the 28 finished days before each day, kept as
  /// running sums per half hour (one pass, not a rescan per day).
  public static func fill(
    _ days: [Day], sessions: [String: [GymSession]], today: String, timeZone: TimeZone = FoodDay.timeZone
  ) -> [String: Filled] {
    let sorted = days.sorted { $0.day < $1.day }
    let classes = sorted.map { $0.classes.map { Array($0.utf8) } }
    let cover = sorted.map { sessionCover(sessions[$0.day] ?? [], day: $0.day, timeZone: timeZone) }
    // Half hours a day can teach: fully worn, outside sessions, finished day.
    func samples(_ i: Int) -> [(k: Int, kcal: Double)] {
      guard sorted[i].day < today, let c = classes[i], let kcal = sorted[i].kcal, kcal.count == halfHours else { return [] }
      return slots(c, limit: c.count).enumerated().compactMap { k, s in
        s.known == perSlot && s.worn == perSlot && cover[i][k] == 0 ? (k, kcal[k]) : nil
      }
    }
    var sum = Array(repeating: 0.0, count: halfHours)
    var count = Array(repeating: 0, count: halfHours)
    var allSum = 0.0
    var allCount = 0
    func add(_ i: Int, _ sign: Double) {
      for s in samples(i) {
        sum[s.k] += sign * s.kcal
        count[s.k] += Int(sign)
        allSum += sign * s.kcal
        allCount += Int(sign)
      }
    }
    var lo = 0
    var hi = 0
    var out: [String: Filled] = [:]
    for (i, d) in sorted.enumerated() {
      let from = FoodDay.addDays(d.day, -usualDays)
      while hi < i { add(hi, 1); hi += 1 }
      while lo < hi && sorted[lo].day < from { add(lo, -1); lo += 1 }

      guard let c = classes[i] else {
        // No 5-minute classes: Oura's non-wear seconds over the whole day.
        if let s = d.nonWearS, d.day < today {
          out[d.day] = Filled(wear: Wear(wornMinutes: max(0, 1440 - s / 60), minutes: 1440, filledKcal: 0), kcal: d.kcal)
        }
        continue
      }
      // Today: only up to the ring's last sync (after it, Oura sends filler).
      let limit =
        d.day < today
        ? c.count
        : d.through.map { Int(((ActivityMinutes.minutesIntoDay($0, day: d.day, timeZone: timeZone) - ActivityMinutes.dayStart) / classMin).rounded(.down)) }
          ?? 0
      let sl = slots(c, limit: limit)
      let known = sl.reduce(0) { $0 + $1.known }
      let worn = sl.reduce(0) { $0 + $1.worn }
      var kcal = d.kcal
      var added = 0.0
      if var k = kcal, k.count == halfHours {
        let fallback = allCount > 0 ? allSum / Double(allCount) : 0
        for j in 0..<halfHours where sl[j].known > sl[j].worn {
          let off = Double(sl[j].known - sl[j].worn) / Double(perSlot) * (1 - cover[i][j])
          if off <= 0 { continue }
          let usual = count[j] >= minSamples ? sum[j] / Double(count[j]) : fallback
          let v = usual * off
          k[j] += v
          added += v
        }
        kcal = k
      }
      out[d.day] = Filled(wear: Wear(wornMinutes: Double(worn * 5), minutes: Double(known * 5), filledKcal: added), kcal: kcal)
    }
    return out
  }
}
