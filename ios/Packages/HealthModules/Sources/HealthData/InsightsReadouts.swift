// Insights' readout (step 7a), read from the local database only:
// subjects 1–7 (Last week review,
// Maintenance calories, Protein per meal, Fiber and micronutrients vs
// NNR 2023, Deload check, Sleep regularity). Eating before bed reads
// DoseData's nights since 2026-11-12 (DoseReadouts.swift, MealTiming).
import Foundation
import GRDB
import HealthCore

public struct InsightsProtein: Sendable, Equatable {
  public struct Day: Sendable, Equatable, Identifiable {
    public let day: String
    public let adequate: Int
    public let meals: Int
    public var id: String { day }
    public init(day: String, adequate: Int, meals: Int) {
      self.day = day
      self.adequate = adequate
      self.meals = meals
    }
  }
  public let thresholdG: Double
  public let avgAdequate: Double?
  public let days: [Day]
  public init(thresholdG: Double, avgAdequate: Double?, days: [Day]) {
    self.thresholdG = thresholdG
    self.avgAdequate = avgAdequate
    self.days = days
  }
}

public struct InsightsRegularity: Sendable, Equatable {
  public struct Bar: Sendable, Equatable, Identifiable {
    public let day: String
    /// Minutes from midnight (may be < 0 before midnight).
    public let bed: Double
    /// Minutes from midnight (0–1439).
    public let wake: Double
    public let source: Device
    public var id: String { day }
    public init(day: String, bed: Double, wake: Double, source: Device) {
      self.day = day
      self.bed = bed
      self.wake = wake
      self.source = source
    }
  }
  public let result: Regularity?
  public let chart: [Bar]
  public init(result: Regularity?, chart: [Bar]) {
    self.result = result
    self.chart = chart
  }
}

public struct InsightsHome: Sendable, Equatable {
  public let today: String
  public let foodToday: String
  public let trendKg: Double?
  public let targets: FoodTargets
  public let maintenance: Maintenance?
  public let tdee: TdeeResult
  public let protein: InsightsProtein?
  public let regularity: InsightsRegularity
  public let deload: DeloadResult
  public let hrvSource: Device?
  public let ouraConnected: Bool
  public let profile: ProfileBasics
  public let review: WeeklyReview
  /// Training volume: the last 30 food days' hard sets a week per muscle.
  public let volume: TrainingVolume
}

extension LoggedItem {
  var gapItem: GapItem {
    GapItem(grams: grams, kcal100g: per100.kcal, fiber100g: per100.fiber, micros100: micros100, substance: substance)
  }
}

extension Readouts {
  public func insightsHome() -> Values<InsightsHome> {
    let now = now
    return observeValue { db in try Self.insightsHome(db, now: now()) }
  }

  static func insightsHome(_ db: Database, now: Date) throws -> InsightsHome {
    let today = FoodDay.dayKey(now)
    let ruleFoodToday = FoodDay.foodDayKey(now)
    // The longest window read here; it covers the HRV normal's too (OneConstantTests.theHistoryFetchCoversTheHrvWindow).
    let from = FoodDay.addDays(ruleFoodToday, -Energy.historyDays)
    let healthFrom = FoodDay.addDays(today, -Energy.historyDays)
    let lastWeekDay = Today.lastWeekMonday(today)
    let lastWeekSince = zonedIso(lastWeekDay)

    let health = try health(db, fromDay: min(from, healthFrom), now: now)
    let windows = NightsOut.windows(health.nightsOut)
    let foodToday = NightsOut.foodDayOf(epochMs(now), windows)
    let hrvStatus = Readiness.hrvStatus(health.ouraNights, today: today)
    let hrvSource: Device? = hrvStatus != nil || health.oura ? .oura : nil

    let entries = try loggedEntries(db, fromDay: from, toDay: ruleFoodToday)
    let marks = try Row.fetchAll(
      db, sql: "SELECT day, status FROM food_day_marks WHERE day >= ? ORDER BY day", arguments: [from]
    ).map {
      FoodDayMarkRow(day: $0["day"], status: ($0["status"] as String) == "fasted" ? .fasted : .notLogged)
    }
    let targets = try foodTargets(db)
    let profile = try profileBasics(db)
    let trend = try weightPoints(db)
    let trendKg = trend.last?.trend

    // Meals only (drinks, energy drinks and supplements count in calories,
    // not as meals); none on a day marked not logged for food.
    let foodMarked = try foodMarkedDays(db)
    var mealsByDay: [String: [LoggedEntry]] = [:]
    for e in DayMarks.counted(entries, day: \.day, without: foodMarked) where !e.isNonMeal {
      mealsByDay[e.day, default: []].append(e)
    }

    let days = DayMarks.countedDays(entries.map(\.entryLike), fasted: Nutrition.fastedDays(marks), foodMarked: foodMarked)
    let yesterday = FoodDay.addDays(foodToday, -1)
    var intakeByDay: [String: Double] = [:]
    for (d, s) in days where d <= yesterday && s.logged { intakeByDay[d] = s.totals.kcal }

    // 1. Maintenance calories and daily goal (same activity window as Today).
    let activity = health.activity.filter { $0.day >= healthFrom }
    let maintenance = Energy.estimateMaintenance(
      today: foodToday, intakeByDay: intakeByDay, trend: trend, activity: activity, profile: profile,
      learnDays: Energy.learnDays, digestionFromEaten: true)
    let model = Energy.goalModel(
      maintenance, fixedDailyKcal: targets.dailyKcal.map(Double.init), deficit: Double(targets.deficitKcal))
    let goalFn = Energy.goalFn(model: model, activeByDay: Energy.activeByDay(activity))
    let tdee = maintenance?.measured ?? Energy.estimateTdee(intakeByDay: intakeByDay, trend: trend, to: yesterday, days: Energy.windowDays)

    // 2. Protein per meal, the last `Insights.proteinDays` food days.
    var protein: InsightsProtein?
    if let trendKg {
      let thresholdG = Nutrition.proteinMealThreshold(trendKg)
      let n = Insights.proteinDays
      let list = (0..<n).map { i -> InsightsProtein.Day in
        let d = FoodDay.addDays(foodToday, i - (n - 1))
        // Meals within an hour of each other count once (batch D).
        let meals = (mealsByDay[d] ?? []).map { (atMs: $0.eatenAt.flatMap(parseMs), protein: $0.macros.protein) }
        let p = Insights.proteinFeedings(meals, thresholdG: thresholdG)
        return InsightsProtein.Day(day: d, adequate: p.adequate, meals: p.count)
      }
      let avgAdequate = Stats.mean(list.filter { $0.meals > 0 }.map { Double($0.adequate) })
      protein = InsightsProtein(thresholdG: thresholdG, avgAdequate: avgAdequate, days: list)
    }

    // 4. Last completed Monday–Sunday week.
    let times = try activityTimes(db, since: lastWeekSince)
    let intakeLastWeek = try intakeEntries(db, since: lastWeekSince).map(\.log)
    let weekSubstances = Exposures.substancesByDay(entries.map(\.foodLog), intakeLastWeek) {
      NightsOut.foodDayOf(parseMs($0) ?? 0, windows)
    }
    let review = Today.weeklyReview(
      today: today, days: days, goal: goalFn, proteinTarget: targets.dailyProteinG.map(Double.init), trend: trend,
      sessions: times.sessions, runs: times.runs, nights: health.nights, hrvSource: hrvSource, photos: try reviewPhotos(db, monday: lastWeekDay),
      substances: weekSubstances, substancesNotLogged: DayMarks.substanceDays(try dayMarks(db)))

    // 5. Sleep regularity & last 28 nights chart.
    let chartAfter = FoodDay.addDays(today, -28)
    let chart = health.nights.compactMap { n -> InsightsRegularity.Bar? in
      guard n.day > chartAfter, let bs = n.bedtimeStart, let be = n.bedtimeEnd,
        let bed = SleepRegularity.bedMinutes(bs), let wake = FoodDay.localMinutes(be)
      else { return nil }
      return InsightsRegularity.Bar(day: n.day, bed: bed, wake: wake, source: n.source)
    }
    let regularity = InsightsRegularity(
      result: SleepRegularity.compute(health.nights, today: today), chart: chart)

    // 6. Deload hint (its 12 completed weeks and this one + HRV readiness).
    let sets = try deloadSets(db, from: sinceIso(now, days: Double((Deload.readWeeks + 1) * 7)), to: nil)
    let deload = Deload.hint(sets: sets, today: today, hrv: hrvStatus)

    // 7. Training volume: Train's Month numbers (30 food days from 04:00).
    let library = Dictionary(try exercises(db).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let trainToday = FoodDay.foodDayKey(now)
    let volume = Muscles.volume(Muscles.hardSets(try monthSets(db, foodToday: trainToday, known: library), today: trainToday))

    return InsightsHome(
      today: today, foodToday: foodToday, trendKg: trendKg, targets: targets, maintenance: maintenance, tdee: tdee,
      protein: protein, regularity: regularity, deload: deload,
      hrvSource: hrvSource, ouraConnected: health.oura, profile: profile, review: review,
      volume: volume)
  }
}
