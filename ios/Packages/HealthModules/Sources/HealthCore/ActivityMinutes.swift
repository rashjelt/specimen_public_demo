// Oura's activity by half hour and what is built on it (step 4b): the
// split of the day's active kcal into half hours, gym calories from the
// Train log and the night-out shift of activity after 04:00; the evening
// activity estimate for Suggest a meal is in EveningActivity.swift. Times are food-day minutes (04:00 =
// 240, 01:00 the next night = 1500). Checked in GoalFixtureTests.
import Foundation

/// One Oura day with its minute data.
public struct ActivityDay: Sendable, Equatable {
  public var day: String
  public var activeKcal: Double?
  public var totalKcal: Double?
  public var rest: [Double]?
  public var active: [Double]?
  public var through: String?
  public init(day: String, activeKcal: Double?, totalKcal: Double?, rest: [Double]?, active: [Double]?, through: String?) {
    self.day = day
    self.activeKcal = activeKcal
    self.totalKcal = totalKcal
    self.rest = rest
    self.active = active
    self.through = through
  }
}

public enum SplitRule: String, Sendable { case all, active }

public struct Split: Sendable, Equatable {
  public var rule: SplitRule
  public var error: Double?
  public var days: Int
}

/// A logged gym session. `start`–`end` is the gym's
/// own minutes; `matchStart`–`matchEnd` the wider window a Watch flat
/// stretch is matched over (the same unless `GymWindow` says otherwise).
public struct GymSession: Sendable, Equatable {
  /// The workout's id (Train → Recent sessions finds its kcal by it).
  public var id: String?
  public var start: String
  public var end: String
  public var sets: GymSets
  public var matchStart: String
  public var matchEnd: String
  public init(start: String, end: String, sets: GymSets = GymSets(), matchStart: String? = nil, matchEnd: String? = nil) {
    self.start = start
    self.end = end
    self.sets = sets
    self.matchStart = matchStart ?? start
    self.matchEnd = matchEnd ?? end
  }
  /// The gym window's length.
  public var minutes: Double { ActivityMinutes.minutesOf(start, end) }
}

/// A session's logged sets for its calories (audit 2026-12-07, G1–G3): a
/// leg set is one whose exercise's primary muscle is a leg muscle
/// (`ActivityMinutes.legMuscles`), any other an upper set; warm-ups apart.
public struct GymSets: Sendable, Equatable {
  public var upper = 0
  public var leg = 0
  public var upperWarmup = 0
  public var legWarmup = 0
  public init(upper: Int = 0, leg: Int = 0, upperWarmup: Int = 0, legWarmup: Int = 0) {
    self.upper = upper
    self.leg = leg
    self.upperWarmup = upperWarmup
    self.legWarmup = legWarmup
  }

  public var isEmpty: Bool { upper + leg + upperWarmup + legWarmup == 0 }

  /// One set, by its exercise's primary muscle (`Muscles.of`).
  public mutating func add(primary: String, warmup: Bool) {
    switch (ActivityMinutes.legMuscles.contains(primary), warmup) {
    case (true, false): leg += 1
    case (true, true): legWarmup += 1
    case (false, false): upper += 1
    case (false, true): upperWarmup += 1
    }
  }
}

/// Specimen's gym window (Apple Health step 2, plan 14a, 2026-11-18): the
/// gym's own minutes run from the Start tap to the last ✓, from the first ✓
/// when Start is more than 15 min before it; a flat stretch is matched
/// over the same start to the later of Done and the last ✓. A workout the
/// Watch recorded is matched from its Start tap whatever the lead, as the
/// recording starts there (workout polish 6a, 2026-11-26). Worked out on
/// read; the server's `started_at` (the first ✓) stays as it is.
public enum GymWindow {
  public static let maxStartLeadMinutes = 15.0  // science: decisions.md 2026-12-07

  /// Where the Watch's Apple Health recording ends: at Done (the Watch's
  /// Finish, or the phone's Done when it arrives) if that is after the
  /// recording's start and before now, else now. Ending at the moment the
  /// Watch hears of a phone Done made the recording longer than the workout.
  public static func recordingEnd(done: Date?, start: Date, now: Date) -> Date {
    guard let done, done > start, done < now else { return now }
    return done
  }

  /// `startTap` is the session's `performed_at`, `ticks` its sets'
  /// `done_at`, `done` its `finished_at`; `watchRecorded`: started on the
  /// Watch, which records from Start. Without a ✓, the stored
  /// `started_at`–`finished_at` as before (sessions from before ✓ times).
  /// A ✓ or Done on a later food day than the workout's start is an edit
  /// made afterwards (before 2026-11-24 an old workout reopened took the
  /// time of the edit): left out, so the window stays on its own day.
  public static func session(
    startTap: String?, ticks: [String], done: String?, storedStart: String?, sets: GymSets = GymSets(),
    watchRecorded: Bool = false
  ) -> GymSession? {
    let all = ticks.compactMap { t in parseMs(t).map { (t, $0) } }
    let startMs = (startTap.flatMap(parseMs) ?? all.map(\.1).min())
    let startDay = startMs.map { FoodDay.foodDayKey(Date(timeIntervalSince1970: $0 / 1000)) }
    func sameDay(_ ms: Double) -> Bool {
      guard let startDay else { return true }
      return FoodDay.foodDayKey(Date(timeIntervalSince1970: ms / 1000)) <= startDay
    }
    let sorted = all.filter { sameDay($0.1) }.sorted { $0.1 < $1.1 }
    let done = done.flatMap { d in parseMs(d).flatMap { sameDay($0) ? d : nil } }
    guard let first = sorted.first, let last = sorted.last else {
      guard let start = storedStart, let end = done, (parseMs(end) ?? 0) > (parseMs(start) ?? 0) else { return nil }
      return GymSession(start: start, end: end, sets: sets)
    }
    var start = first.0
    if let tap = startTap, let t = parseMs(tap), t <= first.1, first.1 - t <= maxStartLeadMinutes * 60_000 { start = tap }
    guard (parseMs(start) ?? 0) < last.1 else { return nil }
    let matchEnd = done.flatMap { d in parseMs(d).flatMap { $0 > last.1 ? d : nil } } ?? last.0
    // A warm-up longer than 15 min stays out of the gym's own minutes, but
    // the Watch's recording (Oura's stretch) covers it.
    var matchStart = start
    if watchRecorded, let tap = startTap, let t = parseMs(tap), t < first.1 { matchStart = tap }
    return GymSession(start: start, end: last.0, sets: sets, matchStart: matchStart, matchEnd: matchEnd)
  }
}

public struct GymBody: Sendable, Equatable {
  public var kg: Double
  public init(kg: Double) { self.kg = kg }
}

public struct FlatStretch: Sendable, Equatable {
  public var start: String
  public var end: String
  public var met: Double
  public init(start: String, end: String, met: Double) {
    self.start = start
    self.end = end
    self.met = met
  }
}

public struct GymDay: Sendable, Equatable {
  public var day: String
  public var activeKcal: Double
  public var kcalPerMetMin: Double
  public var halfHourKcal: [Double]?
  public var stretches: [FlatStretch]
  public var usual: Double
  public init(day: String, activeKcal: Double, kcalPerMetMin: Double, halfHourKcal: [Double]?, stretches: [FlatStretch], usual: Double) {
    self.day = day
    self.activeKcal = activeKcal
    self.kcalPerMetMin = kcalPerMetMin
    self.halfHourKcal = halfHourKcal
    self.stretches = stretches
    self.usual = usual
  }
}

public struct GymCorrection: Sendable, Equatable {
  public var activeKcal: Double
  public var gymKcal: Double
  public var watchKcal: Double?
  public var sessions: [GymSession]
  /// Each session's counted kcal, in `sessions`' order.
  public var perSession: [Double] = []
}

public enum ActivityMinutes {
  static let dayStart = Double(FoodDay.rolloverHours * 60)
  static let dayEnd = dayStart + 1440
  static let slot = 30.0
  static let noon = 720.0

  // MARK: Quantile / upperFence

  public static func quantile(_ xs: [Double], _ p: Double) -> Double? {
    guard !xs.isEmpty else { return nil }
    let s = xs.sorted()
    let h = Double(s.count - 1) * p
    let lo = Int(h.rounded(.down))
    let hi = min(lo + 1, s.count - 1)
    return s[lo] + (h - Double(lo)) * (s[hi] - s[lo])
  }

  /// Tukey's outlier fence: Q3 + this × IQR.
  public static let tukeyIqr = 1.5  // science: decisions.md 2026-11-22

  public static func upperFence(_ xs: [Double]) -> Double? {
    guard let q1 = quantile(xs, 0.25), let q3 = quantile(xs, 0.75) else { return nil }
    return q3 + tukeyIqr * (q3 - q1)
  }

  // MARK: split

  public static func chooseSplit(_ days: [ActivityDay], today: String) -> Split {
    var all: [Double] = []
    var act: [Double] = []
    for d in days {
      guard d.day < today, let rest = d.rest, let active = d.active, let a = d.activeKcal, let t = d.totalKcal, a > 0 else {
        continue
      }
      let perMetMin = (t - a) / 1440
      if !(perMetMin > 0) { continue }
      let sa = Stats.sum(active)
      let sall = sa + Stats.sum(rest)
      if sall > 0 { all.append(abs(log(sall * perMetMin / a))) }
      if sa > 0 { act.append(abs(log(sa * perMetMin / a))) }
    }
    let mAll = Stats.median(all)
    let mAct = Stats.median(act)
    if mAll == nil && mAct == nil { return Split(rule: .all, error: nil, days: 0) }
    let rule: SplitRule = mAct != nil && (mAll == nil || mAct! < mAll!) ? .active : .all
    let e = (rule == .all ? mAll : mAct)!
    return Split(rule: rule, error: exp(e) - 1, days: rule == .all ? all.count : act.count)
  }

  private static func weights(_ d: ActivityDay, _ rule: SplitRule) -> [Double] {
    let rest = d.rest ?? []
    return d.active!.enumerated().map { k, a in rule == .all ? a + (k < rest.count ? rest[k] : 0) : a }
  }

  public static func halfHourKcal(_ d: ActivityDay, _ rule: SplitRule) -> [Double]? {
    guard d.rest != nil, d.active != nil, let a = d.activeKcal, a >= 0 else { return nil }
    let w = weights(d, rule)
    let total = Stats.sum(w)
    if total <= 0 { return a == 0 ? w.map { _ in 0 } : nil }
    return w.map { $0 * a / total }
  }

  public static func kcalPerMetMin(_ d: ActivityDay, _ rule: SplitRule) -> Double? {
    guard d.rest != nil, d.active != nil, let a = d.activeKcal else { return nil }
    let total = Stats.sum(weights(d, rule))
    return total > 0 ? a / total : nil
  }

  /// Active kcal between two food-day minutes (half hours pro rata).
  public static func windowKcal(_ kcal: [Double], from: Double, to: Double) -> Double {
    var s = 0.0
    for (k, v) in kcal.enumerated() {
      let a = dayStart + slot * Double(k)
      let overlap = min(a + slot, to) - max(a, from)
      if overlap > 0 { s += v * overlap / slot }
    }
    return s
  }

  /// Bedtime as minutes after noon (23:30 → 690, 01:00 → 780).
  public static func minutesAfterNoon(_ iso: String, timeZone: TimeZone = FoodDay.timeZone) -> Double {
    let m = FoodDay.localMinutes(iso, timeZone: timeZone) ?? 0
    return (m >= 720 ? m - 1440 : m) + noon
  }

  public static func afterNoonToDayMin(_ m: Double) -> Double { noon + m }

  /// Food-day minutes of an instant on `day`, from its 04:00, kept within the day.
  public static func minutesIntoDay(_ iso: String, day: String, timeZone: TimeZone = FoodDay.timeZone) -> Double {
    let start = FoodDay.startMs(day, timeZone: timeZone)
    let t = parseMs(iso) ?? start
    return min(dayEnd, max(dayStart, dayStart + (t - start) / 60_000))
  }

  // MARK: Gym calories

  /// Net kcal per kg of body weight a working set: leg sets cost about
  /// twice upper ones in breathing studies (decisions.md 2026-12-07, G1).
  public static let gymKcalPerKgSet = (upper: 0.085, leg: 0.17)  // science: decisions.md 2026-12-07
  /// A warm-up set's share of a working set (G3).
  public static let gymWarmupShare = 0.6  // science: decisions.md 2026-12-07
  /// A session with no sets logged (the Compendium's several exercises, 8–15 reps).
  public static let gymMinMet = 3.5  // science: decisions.md 2026-12-07
  /// The most a session counts over its window (vigorous lifting).
  public static let gymMaxMet = 6.0  // science: decisions.md 2026-12-07
  public static let gymMinMinutes = 5.0  // science: decisions.md 2026-11-22
  public static let gymMinInside = 0.5  // science: decisions.md 2026-11-22
  /// The primary muscles that make a leg set (G2); any other, or none, an upper set.
  public static let legMuscles: Set<String> = ["Quads", "Hamstrings", "Glutes"]

  static func minutesOf(_ start: String, _ end: String) -> Double { ((parseMs(end) ?? 0) - (parseMs(start) ?? 0)) / 60_000 }

  static func metKcal(_ met: Double, _ kg: Double, _ minutes: Double) -> Double { (met - 1) * kg * minutes / 60 }

  /// Net kcal: body kg × (per-set kcal × sets), a warm-up at its share, at
  /// most `gymMaxMet` over the gym window; `gymMinMet` with no sets logged.
  public static func sessionKcal(_ s: GymSession, body: GymBody) -> Double {
    let m = minutesOf(s.start, s.end)
    if s.sets.isEmpty { return metKcal(gymMinMet, body.kg, m) }
    let upper = Double(s.sets.upper) + gymWarmupShare * Double(s.sets.upperWarmup)
    let leg = Double(s.sets.leg) + gymWarmupShare * Double(s.sets.legWarmup)
    let bySets = body.kg * (gymKcalPerKgSet.upper * upper + gymKcalPerKgSet.leg * leg)
    return min(metKcal(gymMaxMet, body.kg, m), bySets)
  }

  static func overlap(_ a: (String, String), _ b: (String, String)) -> Double {
    let ms = min(parseMs(a.1) ?? 0, parseMs(b.1) ?? 0) - max(parseMs(a.0) ?? 0, parseMs(b.0) ?? 0)
    return max(0, ms / 60_000)
  }

  public static func gymCorrection(_ d: GymDay, sessions: [GymSession], body: GymBody, timeZone: TimeZone = FoodDay.timeZone)
    -> GymCorrection?
  {
    let logged = sessions.filter { minutesOf($0.start, $0.end) >= gymMinMinutes }
    if logged.isEmpty { return nil }
    let f = d.kcalPerMetMin
    // Matched over the wider window; the minutes outside the gym's own
    // window (walks, after the last set) are the usual awake minute.
    func inside(_ st: FlatStretch, matching: Bool) -> Double {
      min(
        minutesOf(st.start, st.end),
        logged.reduce(0) {
          $0 + overlap((st.start, st.end), matching ? ($1.matchStart, $1.matchEnd) : ($1.start, $1.end))
        })
    }
    let used = d.stretches.filter { inside($0, matching: true) >= gymMinInside * minutesOf($0.start, $0.end) }
    var removed = 0.0
    var outside = 0.0
    for st in used {
      let m = minutesOf(st.start, st.end)
      removed += (st.met - 1) * m * f
      outside += d.usual * (m - inside(st, matching: false)) * f
    }
    var ring = 0.0
    var gym = 0.0
    var perSession: [Double] = []
    for s in logged {
      let inStretches = used.reduce(0) { $0 + ($1.met - 1) * overlap(($1.start, $1.end), (s.start, s.end)) * f }
      let counted =
        d.halfHourKcal.map {
          windowKcal(
            $0, from: minutesIntoDay(s.start, day: d.day, timeZone: timeZone),
            to: minutesIntoDay(s.end, day: d.day, timeZone: timeZone))
        } ?? 0
      let ringPart = max(0, counted - inStretches)
      ring += ringPart
      let kcal = max(sessionKcal(s, body: body), ringPart)
      gym += kcal
      perSession.append(jsRound(kcal))
    }
    return GymCorrection(
      activeKcal: jsRound(max(0, d.activeKcal - removed + outside - ring + gym)), gymKcal: jsRound(gym),
      watchKcal: used.isEmpty ? nil : jsRound(removed), sessions: logged, perSession: perSession)
  }

  // MARK: The night-out shift

  /// Oura's active kcal between 04:00 and a night's end moves to the night's day.
  public static func shiftNightActivity(
    _ activity: [DayActivity], halfHours: [String: [Double]], nights: [(day: String, end: Double)],
    timeZone: TimeZone = FoodDay.timeZone
  ) -> [DayActivity] {
    var byDay: [String: DayActivity] = [:]
    for a in activity { byDay[a.day] = a }
    for n in nights {
      let next = FoodDay.addDays(n.day, 1)
      let minutes = min(1440, (n.end - FoodDay.startMs(next, timeZone: timeZone)) / 60_000)
      guard minutes > 0, let kcal = halfHours[next], var from = byDay[next], from.source == .oura, let fa = from.activeKcal
      else { continue }
      let to = byDay[n.day]
      if let to, to.source != .oura { continue }
      let moved = min(fa, jsRound(windowKcal(kcal, from: dayStart, to: dayStart + minutes)))
      if moved <= 0 { continue }
      from.activeKcal = fa - moved
      from.nightKcal -= moved
      byDay[next] = from
      if var t = to {
        t.activeKcal = (t.activeKcal ?? 0) + moved
        t.nightKcal += moved
        byDay[n.day] = t
      } else {
        byDay[n.day] = DayActivity(
          day: n.day, source: .oura, steps: nil, activeKcal: moved, restingKcal: nil, asOf: nil, deviceKcal: 0, nightKcal: moved)
      }
    }
    return byDay.values.sorted { $0.day < $1.day }
  }
}
