// The calorie goal and Suggest a meal (step 4b), read from the local
// database only. `Readouts.health` is getHealth: one activity record per day from Oura, the
// ring's gaps filled (a finished day it counted nothing for is off all
// day), logged gym sessions counted from the Train log on Oura days, Oura's active kcal
// after 04:00 moved to a night out's day, and Oura's nights, each marked
// for alcohol or nicotine before sleep. `foodGoal` is
// the calorie goal; `suggestData` is Suggest a meal's inputs.
import Foundation
import GRDB
import HealthCore

/// What getHealth gives the screens that need activity and nights.
public struct HealthActivity: Sendable, Equatable {
  public let activity: [DayActivity]
  public let ouraNights: [Night]
  /// One night per wake-up day with sleep in it, marked.
  public let nights: [Night]
  public let nightsOut: [NightInfo]
  public let oura: Bool

  /// Each day's steps; a ring-off or missing day has none (not 0).
  public var stepsByDay: [String: Double] {
    var out: [String: Double] = [:]
    for a in activity { if let s = a.steps { out[a.day] = s } }
    return out
  }
}

/// Food's calorie goal.
public struct FoodGoal: Sendable, Equatable {
  public let model: GoalModel?
  public let activeByDay: [String: Double]
  public let maintenance: Maintenance?
  /// Logged kcal per complete food day.
  public let intakeByDay: [String: Double]
  public let activity: [DayActivity]
  public let proteinG: Double?

  /// The goal total on a food day (nil without a goal).
  public func total(_ day: String) -> Double? { Energy.dayGoal(model, activeKcal: activeByDay[day])?.total }
  public func dayGoal(_ day: String) -> DayGoal? { Energy.dayGoal(model, activeKcal: activeByDay[day]) }
  public func activity(on day: String) -> DayActivity? { activity.first { $0.day == day } }
  /// A complete past day's burn with digestion from what was eaten (nil
  /// without a learned-maintenance goal or a logged day).
  public func burn(on day: String) -> Double? {
    intakeByDay[day].flatMap { Energy.dayBurn(model, activeKcal: activeByDay[day], eaten: $0) }
  }

  /// The goal you see today, kept in daily_goals when Food is viewed.
  public func snapshot(today: String) -> GoalSnapshot? {
    let a = activity(on: today)
    return Energy.goalSnapshot(
      day: today, model: model, restingFrom: maintenance?.resting.from,
      activity: a.map { ($0.activeKcal, $0.source.rawValue) }, proteinG: proteinG)
  }

  /// Last complete days: average eaten vs estimated burned (Goals' line).
  public var balance: (days: Int, eaten: Double, burned: Double)? {
    let b = Energy.energyBalance((maintenance?.recentDays ?? []).map { ($0.day, intakeByDay[$0.day], $0.kcal) })
    return b.map { ($0.days, $0.eaten, $0.burned) }
  }
}

/// Suggest a meal's inputs.
public struct SuggestData: Sendable, Equatable {
  public let model: EveningModel
  public let activeSoFar: Double?
  public let uses: [String: Double]
  public let usualTime: [String: Double]
  public let declined: Set<String>
}

extension Readouts {
  /// Suggest a meal's data, read once when the sheet opens.
  public func suggestData(today: String) async throws -> SuggestData {
    let now = now()
    return try await database.writer.read { db in try Self.suggestData(db, today: today, now: now) }
  }

  /// What the evening model reads: Oura's half hours, the nights and each day's last meal.
  static func eveningInputs(_ db: Database, today: String, now: Date, entries: [LoggedEntry]) throws
    -> (health: HealthActivity, activity: [ActivityDay], lastMeals: [String: Double])
  {
    let from = FoodDay.addDays(FoodDay.dayKey(now), -(2 * EveningActivity.windowDays + 5))
    let health = try health(db, fromDay: from, now: now)
    var lastMeals: [String: Double] = [:]
    let counted = DayMarks.counted(entries, day: \.day, without: try foodMarkedDays(db))
    for (day, s) in Nutrition.summarizeDays(counted.map(\.entryLike)) where day < today {
      if let w = s.window { lastMeals[day] = w.lastMin }
    }
    return (health, try activityHistory(db, fromDay: from).map(\.day), lastMeals)
  }

  static func num(_ r: Row, _ c: String) -> Double? { Double.fromDatabaseValue(r[c] as DatabaseValue) }

  static func jsonNumbers(_ v: Any?) -> [Double]? {
    (v as? [Any])?.map { ($0 as? NSNumber)?.doubleValue ?? Double("\($0)") ?? .nan }
  }

  /// Oura's half hours, flat stretches and wear since `fromDay` (getActivityHistory).
  static func activityHistory(_ db: Database, fromDay: String) throws -> [(
    day: ActivityDay, flat: (stretches: [FlatStretch], usual: Double)?, wear: (classes: String?, nonWearS: Double?, steps: Double?)
  )] {
    try Row.fetchAll(
      db,
      sql: """
        SELECT day, steps, active_kcal, total_kcal, activity_halfhours, activity_through, flat_stretches, class_5_min, non_wear_s
        FROM oura_daily WHERE day >= ? ORDER BY day
        """, arguments: [fromDay]
    ).map { r in
      func json(_ c: String) -> [String: Any]? {
        (r[c] as String?).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
      }
      let h = json("activity_halfhours")
      let rest = jsonNumbers(h?["rest"])
      let active = jsonNumbers(h?["active"])
      let f = json("flat_stretches")
      var flat: (stretches: [FlatStretch], usual: Double)?
      if let list = f?["stretches"] as? [[String: Any]] {
        let st = list.compactMap { x -> FlatStretch? in
          guard let s = x["start"] as? String, let e = x["end"] as? String else { return nil }
          return FlatStretch(start: s, end: e, met: (x["met"] as? NSNumber)?.doubleValue ?? 0)
        }
        flat = (st, (f?["usual"] as? NSNumber)?.doubleValue ?? 0)
      }
      let both = rest != nil && active != nil
      return (
        ActivityDay(
          day: r["day"], activeKcal: num(r, "active_kcal"), totalKcal: num(r, "total_kcal"), rest: both ? rest : nil,
          active: both ? active : nil, through: r["activity_through"]), flat, (r["class_5_min"], num(r, "non_wear_s"), num(r, "steps"))
      )
    }
  }

  /// Logged sessions with their gym window (`GymWindow`) and sets by kind
  /// (`GymSets`). A session with a `local_watch_workouts` row was
  /// started on the Watch, which records it from Start.
  static func gymSessions(_ db: Database, fromIso: String) throws -> [GymSession] {
    var sets: [String: [Row]] = [:]
    // Only the window's sessions' sets (not every set ever).
    let window = "SELECT id FROM workout_sessions WHERE julianday(performed_at) >= julianday(?)"
    let watch = try String.fetchSet(
      db, sql: "SELECT session_id FROM local_watch_workouts WHERE session_id IN (\(window))", arguments: [fromIso])
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT s.session_id, s.exercise_id, s.is_warmup, s.done_at, e.name, e.muscle_group, e.secondary_muscles FROM sets s
        LEFT JOIN exercises e ON e.id = s.exercise_id WHERE s.session_id IN (\(window)) ORDER BY s.rowid
        """,
      arguments: [fromIso])
    {
      sets[r["session_id"], default: []].append(r)
    }
    // Each exercise's primary muscle once: an older exercise stored as
    // "Legs" resolves by its name (the name guess is a run of regexes).
    var primaries: [String: String] = [:]
    func primary(_ r: Row) -> String {
      let id: String = r["exercise_id"]
      if let p = primaries[id] { return p }
      // A deleted exercise counts as an upper set.
      guard let name = r["name"] as String?, let group = r["muscle_group"] as String? else { return "" }
      let p = Muscles.of(name: name, muscleGroup: group, secondary: list(r["secondary_muscles"])).primary
      primaries[id] = p
      return p
    }
    return try Row.fetchAll(
      db,
      sql: "SELECT id, performed_at, started_at, finished_at FROM workout_sessions WHERE julianday(performed_at) >= julianday(?)",
      arguments: [fromIso]
    ).compactMap { s in
      let list = sets[s["id"] as String] ?? []
      var kinds = GymSets()
      for r in list { kinds.add(primary: primary(r), warmup: r["is_warmup"]) }
      var g = GymWindow.session(
        startTap: s["performed_at"], ticks: list.compactMap { $0["done_at"] as String? }, done: s["finished_at"],
        storedStart: s["started_at"], sets: kinds, watchRecorded: watch.contains(s["id"] as String))
      g?.id = s["id"]
      return g
    }
  }

  static func weightPoints(_ db: Database) throws -> [TrendPoint] {
    WeightTrend.points(
      try Row.fetchAll(db, sql: "SELECT measured_at, kg FROM body_weights").compactMap { r in
        Timestamp.parse(r["measured_at"] as String).map { ($0, r["kg"] as Double) }
      })
  }

  static func profileBasics(_ db: Database) throws -> ProfileBasics {
    let p = try Row.fetchOne(db, sql: "SELECT sex, height_cm, birth_date FROM profile LIMIT 1")
    return ProfileBasics(
      sex: (p?["sex"] as String?).flatMap(Sex.init(rawValue:)), heightCm: p?["height_cm"], birthDate: p?["birth_date"])
  }

  /// Everything since `fromDay` (getHealth).
  static func health(_ db: Database, fromDay: String, now: Date) throws -> HealthActivity {
    let today = FoodDay.dayKey(now)
    let sleep = try sleepNights(db, fromDay: fromDay, now: now)
    let nightsOut = sleep.nightsOut
    let nowMs = epochMs(now)
    // The food day still running counts only up to the ring's last sync.
    let running = FoodDay.foodDayKey(now)
    let ouraRows = try Row.fetchAll(
      db, sql: "SELECT day, steps, active_kcal, total_kcal, class_5_min FROM oura_daily WHERE day >= ? ORDER BY day",
      arguments: [fromDay])
    var ouraActivity = ouraRows.map { r -> DayActivity in
      let day: String = r["day"]
      let steps = num(r, "steps")
      let total = num(r, "total_kcal")
      // A finished day the ring counted nothing for is a day it was off
      // (`WearFill.offAllDay`): 0 kcal here, the usual added below; its
      // steps unknown, as a missing day's, so Oura's 0 isn't a real 0.
      let off = day < running && WearFill.offAllDay(steps: steps, activeKcal: num(r, "active_kcal"), classes: r["class_5_min"])
      let active = off ? 0 : num(r, "active_kcal")
      return DayActivity(
        day: day, source: .oura, steps: off ? nil : steps, activeKcal: active,
        restingKcal: active != nil && total != nil ? total! - active! : nil, asOf: nil, deviceKcal: active)
    }
    // The ring's gaps take the usual of the 28 days before each day, so the
    // half hours and sessions start 28 days earlier (2026-11-18).
    let wearFrom = FoodDay.addDays(fromDay, -WearFill.usualDays)
    let sessions = try gymSessions(db, fromIso: zonedIso(FoodDay.addDays(wearFrom, -1)))
    let history = try activityHistory(db, fromDay: wearFrom)
    // A day between Oura's first and newest it sent nothing for: off too.
    let missing = WearFill.missingDays(history.map(\.day.day), today: running)
    for d in missing where d >= fromDay {
      ouraActivity.append(
        DayActivity(day: d, source: .oura, steps: nil, activeKcal: 0, restingKcal: nil, asOf: nil, deviceKcal: 0))
    }
    var activity = Energy.activeDays(ouraActivity)
    let days = history.map(\.day).filter { $0.day >= fromDay }
    let rule = ActivityMinutes.chooseSplit(days, today: today).rule
    var halfHours: [String: [Double]] = [:]
    for h in history { if let k = ActivityMinutes.halfHourKcal(h.day, rule) { halfHours[h.day.day] = k } }
    var sessionsByDay: [String: [GymSession]] = [:]
    for s in sessions { if let t = Timestamp.parse(s.start) { sessionsByDay[FoodDay.foodDayKey(t), default: []].append(s) } }
    let filled = WearFill.fill(
      history.map { h in
        let d = h.day.day
        if d < running && WearFill.offAllDay(steps: h.wear.steps, activeKcal: h.day.activeKcal, classes: h.wear.classes) {
          return WearFill.offDay(d)
        }
        return WearFill.Day(
          day: d, classes: h.wear.classes, nonWearS: h.wear.nonWearS, kcal: halfHours[d], through: h.day.through)
      } + missing.map(WearFill.offDay), sessions: sessionsByDay, today: running)
    for (day, f) in filled { if let k = f.kcal { halfHours[day] = k } }
    activity = activity.map { a in
      guard a.source == .oura, let f = filled[a.day] else { return a }
      var out = a
      out.wear = f.wear
      out.activeKcal = a.activeKcal.map { $0 + f.wear.filledKcal }
      return out
    }
    if !nightsOut.isEmpty || !sessions.isEmpty {
      if !sessions.isEmpty {
        var perMetMin: [String: Double?] = [:]
        for d in days { perMetMin[d.day] = ActivityMinutes.kcalPerMetMin(d, rule) }
        var flat: [String: (stretches: [FlatStretch], usual: Double)?] = [:]
        for h in history { flat[h.day.day] = h.flat }
        activity = withGym(
          activity, sessions: sessions, halfHours: halfHours, perMetMin: perMetMin, flat: flat, trend: try weightPoints(db))
      }
      activity = ActivityMinutes.shiftNightActivity(
        activity, halfHours: halfHours,
        nights: nightsOut.map { ($0.row.day, $0.end.flatMap { parseMs($0.at) } ?? nowMs) })
    }
    return HealthActivity(
      activity: activity, ouraNights: sleep.oura, nights: sleep.nights, nightsOut: nightsOut, oura: !ouraRows.isEmpty)
  }

  /// withGym: Oura days with logged sessions counted from the log.
  static func withGym(
    _ activity: [DayActivity], sessions: [GymSession], halfHours: [String: [Double]], perMetMin: [String: Double?],
    flat: [String: (stretches: [FlatStretch], usual: Double)?], trend: [TrendPoint]
  ) -> [DayActivity] {
    var byDay: [String: [GymSession]] = [:]
    for s in sessions { if let t = Timestamp.parse(s.start) { byDay[FoodDay.foodDayKey(t), default: []].append(s) } }
    return activity.map { a in
      guard let logged = byDay[a.day], a.source == .oura, let active = a.activeKcal,
        // Before the first weigh-in, that weigh-in (the first trend point), as
        // resting does (`Energy.estimateMaintenance`; audit 2026-12-06, 2a).
        let kg = (WeightTrend.on(trend, a.day) ?? trend.first)?.trend, kg != 0
      else { return a }
      let f = flat[a.day] ?? nil
      let body = GymBody(kg: kg)
      let day = GymDay(
        day: a.day, activeKcal: active, kcalPerMetMin: (perMetMin[a.day] ?? nil) ?? kg / 60, halfHourKcal: halfHours[a.day],
        stretches: f?.stretches ?? [], usual: f?.usual ?? 0)
      guard let c = ActivityMinutes.gymCorrection(day, sessions: logged, body: body) else { return a }
      var out = a
      out.activeKcal = c.activeKcal
      out.gym = .init(
        kcal: c.gymKcal, watchKcal: c.watchKcal, replacedKcal: active + c.gymKcal - c.activeKcal,
        sessions: zip(c.sessions, c.perSession).map { .init(id: $0.id, start: $0.start, end: $0.end, kcal: $1) })
      return out
    }
  }

  /// The calorie goal for Food's food day `today`.
  static func foodGoal(
    _ db: Database, today: String, entries: [LoggedEntry], marks: [FoodDayMarkRow], targets: FoodTargets, now: Date,
    health given: HealthActivity? = nil
  ) throws -> FoodGoal {
    let calendarToday = FoodDay.dayKey(now)
    let health = try given ?? health(db, fromDay: FoodDay.addDays(calendarToday, -Energy.historyDays), now: now)
    let yesterday = FoodDay.addDays(today, -1)
    var intake: [String: Double] = [:]
    let days = DayMarks.countedDays(
      entries.map(\.entryLike), fasted: Nutrition.fastedDays(marks), foodMarked: try foodMarkedDays(db))
    for (d, s) in days where d <= yesterday && s.logged {
      intake[d] = s.totals.kcal
    }
    let m = Energy.estimateMaintenance(
      today: today, intakeByDay: intake, trend: try weightPoints(db), activity: health.activity, profile: try profileBasics(db),
      learnDays: Energy.learnDays, digestionFromEaten: true)
    return FoodGoal(
      model: Energy.goalModel(m, fixedDailyKcal: targets.dailyKcal.map(Double.init), deficit: Double(targets.deficitKcal)),
      activeByDay: Energy.activeByDay(health.activity), maintenance: m, intakeByDay: intake, activity: health.activity,
      proteinG: targets.dailyProteinG.map(Double.init))
  }

  /// Suggest a meal's inputs.
  static func suggestData(_ db: Database, today: String, now: Date) throws -> SuggestData {
    let from = FoodDay.addDays(FoodDay.dayKey(now), -(2 * EveningActivity.windowDays + 5))
    let entries = try loggedEntries(db)
    let (health, activity, lastMeals) = try eveningInputs(db, today: today, now: now, entries: entries)
    let suggestions = try Row.fetchAll(
      db,
      sql: "SELECT day, status, created_at, meal_id, items, activity_through, active_so_far, expected_raw, correction FROM meal_suggestions WHERE day >= ?",
      arguments: [from])
    let live = suggestions.compactMap { s -> LiveEstimate? in
      guard (s["status"] as String) == "accepted", let raw = num(s, "expected_raw") else { return nil }
      return LiveEstimate(
        day: s["day"], at: s["created_at"], through: s["activity_through"], activeSoFar: num(s, "active_so_far"), raw: raw,
        correction: num(s, "correction") ?? 0)
    }
    let todaySource = health.activity.first { $0.day == today }?.source ?? (health.oura ? .oura : nil)
    let model = EveningActivity.model(
      today: today, activity: activity, nights: health.nights.map { ($0.day, $0.bedtimeStart) }, lastMeals: lastMeals, live: live,
      todaySource: todaySource, markedEvenings: Marks.markedEvenings(health.nights, nightsOut: health.nightsOut))

    let lo = FoodDay.addDays(today, -EveningActivity.windowDays)
    var uses: [String: Double] = [:]
    var times: [String: [Double]] = [:]
    for e in entries where e.day >= lo && e.day <= today && !e.isNonMeal {
      var keys = Set<String>()
      if let m = e.mealId { keys.insert("meal:\(m)") }
      for i in e.items { if let f = i.foodId { keys.insert("food:\(f)") } }
      for k in keys {
        uses[k, default: 0] += 1
        if let at = e.eatenAt, let m = FoodDay.foodDayMinutes(at, day: e.day) { times[k, default: []].append(m) }
      }
    }
    var usualTime: [String: Double] = [:]
    for (k, v) in times { usualTime[k] = Stats.median(v) }
    let declinedFrom = epochMs(now) - 14 * Stats.dayMs
    var declined = Set<String>()
    for s in suggestions where (s["status"] as String) == "declined" && (parseMs(s["created_at"]) ?? 0) >= declinedFrom {
      if let m = s["meal_id"] as String? {
        declined.insert("meal:\(m)")
      } else if let text = s["items"] as String?, let data = text.data(using: .utf8),
        let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], items.count == 1,
        let f = items[0]["food_id"] as? String
      {
        declined.insert("food:\(f)")
      }
    }
    return SuggestData(
      model: model, activeSoFar: activity.first { $0.day == today }?.activeKcal ?? nil, uses: uses, usualTime: usualTime,
      declined: declined)
  }
}
