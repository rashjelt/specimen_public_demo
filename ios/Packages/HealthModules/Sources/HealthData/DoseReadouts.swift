// Insights → Substances and sleep (step 7b), read from the local database
// only. Every
// night since the earliest start (12c: the first caffeine, nicotine, drink
// or night out; each supplement: its own first log), at most a year back.
// Observed on its own, so subjects 1–7 show at once and this one streams in
// after them.
import Foundation
import GRDB
import HealthCore

public struct DoseData: Sendable, Equatable {
  /// The first caffeine, nicotine, drink or night out (ISO); nil before one.
  public let firstLog: String?
  /// Its food day: 12c's nights start here.
  public let start: String?
  /// Empty while supplements are switched off (Settings → Substances).
  public let supplements: [SupplementInfo]
  public let nights: [DoseNight]
  /// Your caffeine half-life from your nights since the first Substances log.
  public let halfLife: HalfLifeFit
  /// Settings → Substances → Show Supplements.
  public let showSupplements: Bool
  /// Settings → Substances → Caffeine-free night (batch D).
  public let caffeineLevel: CaffeineLevel
  /// Settings → Substances → Caffeine half-life, and the hours in use (the
  /// nights' caffeine left at sleep onset is counted with it).
  public let halfLifeSource: HalfLifeSource
  public let halfLifeInUseH: Double
  /// Eating before bed's protein line: each logged food day's protein (g) and the daily target.
  public let proteinByDay: [String: Double]
  public let proteinTargetG: Double?
  /// Alcohol during sleep's messages: biological sex set, any weigh-in.
  public let sexKnown: Bool
  public let hasWeight: Bool
  /// The nights after days marked not logged for substances, left out of
  /// `nights` before anything is counted (`UnknownNights.split`); their days.
  public var unknownNights: [String] = []

  public init(
    firstLog: String?, start: String?, supplements: [SupplementInfo], nights: [DoseNight], halfLife: HalfLifeFit,
    showSupplements: Bool = true, caffeineLevel: CaffeineLevel = .normal, halfLifeSource: HalfLifeSource = .nights,
    halfLifeInUseH: Double = CaffeineClearance.halfLifeHours, proteinByDay: [String: Double] = [:],
    proteinTargetG: Double? = nil, sexKnown: Bool = false, hasWeight: Bool = false
  ) {
    self.sexKnown = sexKnown
    self.hasWeight = hasWeight
    self.proteinByDay = proteinByDay
    self.proteinTargetG = proteinTargetG
    self.caffeineLevel = caffeineLevel
    self.halfLifeSource = halfLifeSource
    self.halfLifeInUseH = halfLifeInUseH
    self.firstLog = firstLog
    self.start = start
    self.supplements = supplements
    self.nights = nights
    self.halfLife = halfLife
    self.showSupplements = showSupplements
  }

  /// 12c's nights: from the first Substances log on, without nights after a
  /// supplement that affects sleep (their own effect isn't modelled).
  public var substanceNights: [DoseNight] { Self.fromStart(nights, start) }

  static func fromStart(_ nights: [DoseNight], _ start: String?) -> [DoseNight] {
    start.map { s in nights.filter { $0.day >= s && $0.affectsSleep.isEmpty } } ?? []
  }
}

extension Readouts {
  public func doseData() -> Values<DoseData> {
    let now = now
    return observeValue { db in try Self.doseData(db, now: now()) }
  }

  static func doseData(_ db: Database, now: Date) throws -> DoseData {
    let today = FoodDay.dayKey(now)
    // A year, plus each night's normal (up to 120 days before it) and the next day's 28 usual days.
    let fromDay = FoodDay.addDays(today, -(Dose.maxDays + max(NightOutcomes.baselineDays, NightOutcomes.usualDays) + 2))
    let sinceIso = zonedIso(fromDay)
    let sinceMs = parseMs(sinceIso) ?? 0
    let health = try health(db, fromDay: fromDay, now: now)
    let foodToday = NightsOut.foodDayOf(epochMs(now), NightsOut.windows(health.nightsOut))

    // The first caffeine, nicotine, drink or night out ever (supplements don't start it).
    var firsts: [String] = []
    if let t = try String.fetchOne(
      db,
      sql: "SELECT taken_at FROM intake_entries WHERE substance IN ('caffeine', 'nicotine') ORDER BY julianday(taken_at) LIMIT 1")
    {
      firsts.append(t)
    }
    if let t = try String.fetchOne(
      db,
      sql: """
        SELECT e.eaten_at FROM food_entries e JOIN food_entry_items i ON i.entry_id = e.id
        WHERE i.abv > 0 AND e.eaten_at IS NOT NULL ORDER BY julianday(e.eaten_at) LIMIT 1
        """)
    {
      firsts.append(t)
    }
    if let t = try String.fetchOne(db, sql: "SELECT started_at FROM nights ORDER BY julianday(started_at) LIMIT 1") {
      firsts.append(t)
    }
    let firstLog = firsts.min { (parseMs($0) ?? 0) < (parseMs($1) ?? 0) }
    let start = firstLog.flatMap(Timestamp.parse).map { FoodDay.foodDayKey($0) }

    let entries = try loggedEntries(db, fromDay: FoodDay.addDays(fromDay, -1), toDay: "9999-12-31")
    let intake = try intakeEntries(db, since: sinceIso)
    let foods = entries.compactMap { e -> FoodLog? in
      guard let at = e.eatenAt, (parseMs(at) ?? 0) >= sinceMs else { return nil }
      let items = e.foodLog.items.filter {
        Alcohol.itemAlcoholG(AlcoholItem(grams: $0.grams, unit: $0.unit, abv: $0.abv, serving: $0.serving)) > 0
          || Exposures.itemCaffeineMg($0) > 0 || $0.substance == "supplement"
      }
      return items.isEmpty ? nil : FoodLog(day: e.day, eatenAt: at, items: items)
    }
    // Food on a day marked not logged for food isn't counted (its drinks and
    // caffeine foods above still are).
    let foodCounted = DayMarks.counted(entries, day: \.day, without: try foodMarkedDays(db))
    let kcal = NightOutcomes.foodKcalByDay(
      foodCounted.map { e in
        DayFood(
          day: e.day, items: e.items.map { .init(abv: $0.abv, substance: $0.substance, kcal100: $0.per100.kcal, grams: $0.grams) })
      })

    // Supplements: every log in the window, and the names logged before it.
    var logs: [(name: String, at: String)] = intake.filter { $0.substance == "supplement" }.map { ($0.name, $0.takenAt) }
    for e in entries {
      guard let at = e.eatenAt else { continue }
      for i in e.items where i.substance == "supplement" { logs.append((i.name, at)) }
    }
    let before =
      try String.fetchAll(
        db, sql: "SELECT name FROM intake_entries WHERE substance = 'supplement' AND julianday(taken_at) < julianday(?)",
        arguments: [sinceIso])
      + String.fetchAll(
        db,
        sql: """
          SELECT i.name FROM food_entry_items i JOIN food_entries e ON e.id = i.entry_id
          WHERE i.substance = 'supplement' AND e.day < ?
          """, arguments: [FoodDay.addDays(fromDay, -1)])
    // Supplements switched off: no supplement subjects (their logs stay saved);
    // one with Show in Insights off isn't a subject either.
    let settings = try substanceSettings(db).0
    let showSupplements = settings.supplements
    let switches = try supplementSwitches(db)
    let supplements =
      showSupplements
      ? SupplementResponse.starts(logs, before: before, fromDay: fromDay).filter { !switches.hidden.contains($0.key) } : []

    // Eating before bed: each food day's last timed meal (meals only, as
    // Today's Last meal → bed) and its protein; its nights start at the first one.
    var mealTimes: [String: [String?]] = [:]
    for e in foodCounted where !e.isNonMeal && e.eatenAt != nil { mealTimes[e.day, default: []].append(e.eatenAt) }
    var lastMeals: [String: String] = [:]
    for (day, times) in mealTimes { lastMeals[day] = Nutrition.lastMealAt(times, day: day) }
    var proteinByDay: [String: Double] = [:]
    for (d, s) in Nutrition.summarizeDays(foodCounted.map(\.entryLike)) where s.logged { proteinByDay[d] = s.totals.protein }

    let since = ([start].compactMap { $0 } + supplements.map(\.since) + [lastMeals.keys.min()].compactMap { $0 }).min()
    let steps = health.stepsByDay
    let profile = try profileBasics(db)
    let sex = profile.sex
    let weights = try weightPoints(db)
    let built =
      since.map {
        DoseNights.build(
          nights: health.nights, nightsOut: health.nightsOut, steps: steps, kcal: kcal, foods: foods,
          intake: intake.map(\.log), since: $0, today: today, foodToday: foodToday, lastMeals: lastMeals,
          halfLifeH: settings.halfLifeH, sex: sex, weights: weights, heightCm: profile.heightCm)
      } ?? []
    // Unknown nights leave every analysis here, Last meal → bed included.
    let (nights, unknownNights) = UnknownNights.split(built, evenings: DayMarks.substanceDays(try dayMarks(db)))
    var data = DoseData(
      firstLog: firstLog, start: start, supplements: supplements, nights: nights,
      halfLife: CaffeineHalfLife.fit(DoseData.fromStart(nights, start)), showSupplements: showSupplements,
      caffeineLevel: settings.caffeineFreeLevel, halfLifeSource: settings.halfLifeSource, halfLifeInUseH: settings.halfLifeH,
      proteinByDay: proteinByDay, proteinTargetG: try foodTargets(db).dailyProteinG.map(Double.init), sexKnown: sex != nil,
      hasWeight: !weights.isEmpty)
    data.unknownNights = unknownNights
    return data
  }
}
