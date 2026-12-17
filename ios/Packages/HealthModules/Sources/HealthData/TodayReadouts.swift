// Today's readout (step 6a), read from the local database only (the
// progress photo day since step 8b1). One getHealth for the goal, the
// readiness note and last night; the gym streak from logged sessions only
// (Apple Health plan 21; recorded strength workouts don't count), the food streak from food
// days with a meal or a Fasted answer (getLoggedFoodDays).
import Foundation
import GRDB
import HealthCore

/// Last night's card, from Oura.
public struct TodayNight: Sendable, Equatable {
  public let night: Night
  /// HRV vs the 14 nights before (same device, marked nights left out), %.
  public let hrvPct: Double?
  /// Minutes from yesterday's last meal to bed.
  public let mealToBedMin: Double?
}

/// Everything Today shows, recomputed after any change.
public struct TodayHome: Sendable, Equatable {
  /// Calendar day (the title, last night, the gym streak).
  public let day: String
  /// The food day now (04:00 rule, or a night out's day).
  public let foodDay: String
  public let totals: Macros
  /// The food day's goal (nil without one).
  public let goal: DayGoal?
  public let proteinTarget: Double?
  public let proteinPerKg: Double?
  /// Yesterday's 0–50 kcal with no meal: the kcal to ask about.
  public let fastingKcal: Double?
  public let profileComplete: Bool
  public let hrv: HrvStatus?
  public let lastNight: TodayNight?
  /// Why there's no night, with or without Oura.
  public let missingNight: String
  /// Each Gym session's day over the last year (one entry per session).
  public let gymDays: [String]
  public let trainedToday: Bool
  public let foodStreak: Int
  public let loggedToday: Bool
  public let week: WeekSummary
  /// The goal you see today, kept in daily_goals when Today is viewed.
  public let snapshot: GoalSnapshot?
  /// When the AM and PM supplement lists show (minutes into the day; nil = off).
  public let amUntil: Double?
  public let pmFrom: Double?
  /// The morning after a night out: its end, to confirm or correct.
  public let nightEnd: NightEndInfo?
  /// The morning after a night out or a marked night: that night's summary.
  public let morning: NightSummary?
  /// Mondays: last week.
  public let review: WeeklyReview?
  /// The progress photo day, when it's due (calendar day).
  public let photoDay: PhotoDayDue?

  public var left: Double? { goal.map { $0.total - totals.kcal } }
  /// Grams to the protein target; below 0 once past it. Nil without a target.
  public var proteinLeft: Double? { proteinTarget.flatMap { $0 > 0 ? $0 - totals.protein : nil } }

  /// This week's sessions and the streak at the gym frequency (Settings → Gym).
  public func gym(frequency: Int) -> WeeklyStreak {
    Today.weeklyStreak(gymDays, minPerWeek: Today.gymStreakMin(frequency: frequency), today: day)
  }
}

/// The night-out end Today asks about.
public struct NightEndInfo: Sendable, Equatable {
  public let id: String
  public let startedAt: String
  /// The end the food days follow now.
  public let endAt: String
  /// sleep | tap | auto | manual
  public let source: String
  /// Oura's data already covers the morning and found no sleep.
  public let noSleepFound: Bool
  public let lastLogAt: String
}

extension Readouts {
  public func todayHome() -> Values<TodayHome> {
    let now = now
    return observeValue { db in try Self.todayHome(db, now: now()) }
  }

  /// Gym streak times since `since`: sessions logged in Specimen only (Apple
  /// Health plan 21), and runs for the Last week review without the
  /// Watch's (saved for the Run tab, counted nowhere yet).
  static func activityTimes(_ db: Database, since: String) throws -> (sessions: [String], runs: [String]) {
    let sessions = try String.fetchAll(
      db, sql: "SELECT performed_at FROM workout_sessions WHERE julianday(performed_at) >= julianday(?)", arguments: [since])
    let runs = try Row.fetchAll(
      db,
      sql: "SELECT started_at, duration_s, source FROM runs WHERE source <> 'apple_health' AND julianday(started_at) >= julianday(?)",
      arguments: [since]
    ).map { TimedActivity(source: $0["source"], startedAt: $0["started_at"], durationS: num($0, "duration_s") ?? 0) }
    return Today.activityTimes(sessions: sessions, runs: runs)
  }

  /// Food days with a meal, plus Fasted days; never a day marked not logged
  /// for food (the streak breaks there, as on any day not logged).
  static func loggedFoodDays(
    _ entries: [LoggedEntry], marks: [FoodDayMarkRow], fromDay: String, foodMarked: Set<String> = []
  ) -> [String] {
    var days = Set(entries.filter { $0.day >= fromDay && !$0.isNonMeal }.map(\.day))
    for m in marks where m.status == .fasted && m.day >= fromDay { days.insert(m.day) }
    return Array(days.subtracting(foodMarked))
  }

  static func todayHome(_ db: Database, now: Date) throws -> TodayHome {
    let today = FoodDay.dayKey(now)
    let yearAgo = FoodDay.addDays(today, -400)
    let health = try health(db, fromDay: FoodDay.addDays(today, -Energy.historyDays), now: now)
    let foodToday = NightsOut.foodDayOf(epochMs(now), NightsOut.windows(health.nightsOut))
    let yesterdayFood = FoodDay.addDays(foodToday, -1)

    let marks = try Row.fetchAll(db, sql: "SELECT day, status FROM food_day_marks ORDER BY day").map {
      FoodDayMarkRow(day: $0["day"], status: ($0["status"] as String) == "fasted" ? .fasted : .notLogged)
    }
    let foodMarked = try foodMarkedDays(db)
    let entries = try loggedEntries(db)
    let targets = try foodTargets(db)
    let goal = try foodGoal(db, today: foodToday, entries: entries, marks: marks, targets: targets, now: now, health: health)
    let days = DayMarks.countedDays(entries.map(\.entryLike), fasted: Nutrition.fastedDays(marks), foodMarked: foodMarked)
    let todaySummary = days[foodToday]
    let totals = todaySummary?.totals ?? .zero

    let times = try activityTimes(db, since: zonedIso(yearAgo))
    let sessionDays = times.sessions.compactMap { Timestamp.parse($0).map { FoodDay.dayKey($0) } }

    // The morning after a night out or a marked night: that night's numbers,
    // and its HRV vs its own normal (nights without alcohol or nicotine).
    let units = NightSummaries.sleepUnits(health.nights, health.nightsOut)
    let morning = try NightSummaries.morningUnit(units, today: today, foodToday: foodToday).flatMap {
      try Self.night(db, day: $0.day, now: now).summary
    }
    let night = health.nights.first { $0.day == today }
    let hrvAvg = night.flatMap { Today.hrvAverageBefore(health.nights, $0) }
    let lastMeal = Nutrition.lastMealAt(
      DayMarks.counted(entries, day: \.day, without: foodMarked).filter { $0.day == yesterdayFood && !$0.isNonMeal }.map(\.eatenAt),
      day: yesterdayFood)
    let lastNight = night.map { n in
      TodayNight(
        night: n,
        hrvPct: morning?.outcomes?.hrv?.diff ?? n.hrv.flatMap { h in hrvAvg.map { (h - $0) / $0 * 100 } },
        mealToBedMin: Today.mealToBedMinutes(lastMeal, n.bedtimeStart))
    }

    let lists = try Row.fetchOne(db, sql: "SELECT today_am, today_am_until, today_pm, today_pm_from FROM profile LIMIT 1")
    let isMonday = FoodDay.weekdayIndex(today) == 0
    let hrvStatus = Readiness.hrvStatus(health.ouraNights, today: today)

    return TodayHome(
      day: today, foodDay: foodToday, totals: totals, goal: goal.dayGoal(foodToday),
      proteinTarget: targets.dailyProteinG.map(Double.init),
      proteinPerKg: Nutrition.proteinPerKg(totals.protein, try trendKg(db)),
      fastingKcal: Nutrition.fastingQuestion(days, marks, yesterdayFood, foodMarked: foodMarked),
      profileComplete: Today.profileComplete(try profileBasics(db)),
      hrv: hrvStatus,
      lastNight: lastNight,
      missingNight: Today.missingNightText(oura: health.oura),
      gymDays: sessionDays,
      trainedToday: sessionDays.contains(today),
      foodStreak: Today.dailyStreak(
        loggedFoodDays(entries, marks: marks, fromDay: yearAgo, foodMarked: foodMarked), today: foodToday),
      loggedToday: todaySummary?.logged ?? false,
      week: Nutrition.summarizeWeek(days, foodToday, goal: goal.total),
      snapshot: goal.snapshot(today: foodToday),
      // No profile row: the defaults (AM until 14:00, PM from 18:00).
      amUntil: lists.map { ($0["today_am"] as Bool) ? num($0, "today_am_until") : nil } ?? 14 * 60,
      pmFrom: lists.map { ($0["today_pm"] as Bool) ? num($0, "today_pm_from") : nil } ?? 18 * 60,
      nightEnd: try nightEnd(db, health.nightsOut, foodToday: foodToday),
      morning: morning,
      review: isMonday
        ? try review(
          db, today: today, days: days, goal: goal, proteinTarget: targets.dailyProteinG.map(Double.init),
          times: times, health: health, hrvSource: hrvStatus != nil || health.oura ? .oura : nil)
        : nil,
      photoDay: try photoDay(db, today: today))
  }

  /// The night out that ended last night and isn't confirmed yet.
  static func nightEnd(_ db: Database, _ nightsOut: [NightInfo], foodToday: String) throws -> NightEndInfo? {
    let yesterdayFood = FoodDay.addDays(foodToday, -1)
    guard
      let n = nightsOut.last(where: {
        $0.end != nil && $0.row.confirmedAt == nil && $0.row.day < foodToday && $0.row.day >= yesterdayFood
      }), let end = n.end, let endMs = parseMs(end.at)
    else { return nil }
    var noSleepFound = false
    if end.source != "sleep",
      let through = try String.fetchOne(
        db, sql: "SELECT activity_through FROM oura_daily WHERE day = ?", arguments: [FoodDay.addDays(n.row.day, 1)]),
      let t = parseMs(through)
    {
      // Oura's minute data already covers the morning, and no sleep came with it.
      noSleepFound = t >= endMs + NightsOut.noSleepDataHours * Stats.hourMs
    }
    let last = NightsOut.lastActiveLog(n.row.startedAt, n.row.endedAt, n.logs, n.row.resumedAt)
    return NightEndInfo(
      id: n.row.id, startedAt: n.row.startedAt, endAt: end.at, source: end.source, noSleepFound: noSleepFound,
      lastLogAt: isoString(ms: last))
  }

  /// Last week's review.
  static func review(
    _ db: Database, today: String, days: [String: DaySummary], goal: FoodGoal, proteinTarget: Double?,
    times: (sessions: [String], runs: [String]), health: HealthActivity, hrvSource: Device?
  ) throws -> WeeklyReview {
    let from = Today.lastWeekMonday(today)
    let windows = NightsOut.windows(health.nightsOut)
    let foods = try loggedEntries(db, fromDay: FoodDay.addDays(from, -1), toDay: today).map(\.foodLog)
    let intake = try intakeEntries(db, since: zonedIso(from)).map(\.log)
    let substances = Exposures.substancesByDay(foods, intake) { NightsOut.foodDayOf(parseMs($0) ?? 0, windows) }
    return Today.weeklyReview(
      today: today, days: days, goal: goal.total, proteinTarget: proteinTarget, trend: try weightPoints(db),
      sessions: times.sessions, runs: times.runs, nights: health.nights, hrvSource: hrvSource, photos: try reviewPhotos(db, monday: from),
      substances: substances, substancesNotLogged: DayMarks.substanceDays(try dayMarks(db)))
  }
}
