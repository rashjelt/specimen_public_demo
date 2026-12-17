// Insights → Micronutrient intake (was Fiber and micronutrients, 2026-11-11):
// the daily average over the food-logged days of the period picked (a week
// to a year) vs NNR 2023. Read when the subject opens, not with the rest of
// Insights: a year of meals takes a moment.
import Foundation
import GRDB
import HealthCore

public enum InsightsNutrients: Sendable, Equatable {
  case ok(days: Int, avgKcal: Double, gaps: [NutrientGap], withSupplements: Bool)
  case notReady(String)
}

extension Readouts {
  /// The last `days` complete food days (today, still going, is left out).
  public func nutrientIntake(days: Int) -> Values<InsightsNutrients> {
    let now = now
    return observeValue { db in try Self.nutrientIntake(db, days: days, now: now()) }
  }

  static func nutrientIntake(_ db: Database, days count: Int, now: Date) throws -> InsightsNutrients {
    let today = FoodDay.dayKey(now)
    let profile = try profileBasics(db)
    guard let sex = profile.sex, let birthDate = profile.birthDate else {
      return .notReady("Set your biological sex assigned at birth and birth date in Settings → Profile.")
    }
    let age = Energy.ageOn(birthDate, today)
    guard let values = Nnr.values(sex: sex, age: age)?.filter({ !NutrientGaps.notCompared.contains($0.key) }) else {
      return .notReady("NNR adult values start at \(Nnr.adultAge).")
    }
    let windows = NightsOut.windows(try nightsOut(db, now: now))
    let foodToday = NightsOut.foodDayOf(epochMs(now), windows)
    let days = (0..<count).map { FoodDay.addDays(foodToday, -1 - $0) }
    let first = days.last ?? foodToday
    // A day either side: a night out moves a log to the food day before.
    // A day marked not logged for food is out, its supplements with it.
    let entries = DayMarks.counted(
      try loggedEntries(db, fromDay: FoodDay.addDays(first, -1), toDay: foodToday), day: \.day, without: try foodMarkedDays(db))
    var mealsByDay: [String: [LoggedEntry]] = [:]
    var nonMealsByDay: [String: [LoggedEntry]] = [:]
    for e in entries {
      if e.isNonMeal { nonMealsByDay[e.day, default: []].append(e) } else { mealsByDay[e.day, default: []].append(e) }
    }
    let since = isoString(ms: FoodDay.startMs(FoodDay.addDays(first, -2)))
    let supplements = try intakeEntries(db, since: since).filter {
      $0.substance == "supplement" || $0.substance == "caffeine"
    }
    var suppByDay: [String: [IntakeEntry]] = [:]
    for e in supplements { suppByDay[NightsOut.foodDayOf(parseMs(e.takenAt) ?? 0, windows), default: []].append(e) }

    // A food-logged day has at least one meal: fasting days and days with
    // nothing logged stay out of the average, and so do supplements on them.
    let items = days.map { d in (mealsByDay[d] ?? []).flatMap { $0.items.map(\.gapItem) } }
    let extra = days.map { d -> GapExtra? in
      let nonMealItems = (nonMealsByDay[d] ?? []).flatMap { $0.items.map(\.gapItem) }
      let daySupp = suppByDay[d] ?? []
      let intake = Micros.intakeMicros(daySupp.map { (substance: $0.substance, dose: $0.dose, content: $0.content) })
      return GapExtra(items: nonMealItems, intake: intake)
    }
    let logged = items.filter { !$0.isEmpty }.count
    if logged >= NutrientGaps.minDays,
      let r = NutrientGaps.compute(days: items, values: values, extra: extra, upper: Nnr.upperLevels(age: age))
    {
      return .ok(days: logged, avgKcal: r.avgKcal, gaps: r.gaps, withSupplements: r.withSupplements)
    }
    return .notReady(
      "Needs at least \(NutrientGaps.minDays) food-logged days in the last \(NutrientGaps.periodText(count)) (\(logged) so far).")
  }
}
