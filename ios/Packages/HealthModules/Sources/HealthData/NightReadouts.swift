// The night summary and Recent nights (step 5c), read from the local
// database only. `sleepNights` is the nights part of getHealth
// (Oura's nights, nights out resolved against logs and sleeps, each
// night marked), shared by `health` (Food, Train's goal), `hrv` (Train) and
// the screens here. `night(day)` is one night's summary
// (nightSummary and nightEntries); the pure
// rules live in HealthCore NightSummary.swift.
import Foundation
import GRDB
import HealthCore

/// A logged drink, caffeine, nicotine or supplement entry in the night's list.
public struct NightEntryRow: Sendable, Equatable, Identifiable {
  public let kind: SubstanceLogRow.Kind
  public let entryId: String
  public let at: String
  public let name: String
  public let detail: String
  public var id: String { "\(kind.rawValue)-\(entryId)" }
}

/// One night's page.
public struct NightScreen: Sendable, Equatable {
  public let day: String
  /// Nil when no sleep or night out is recorded for this night.
  public let summary: NightSummary?
  /// The supplements and medicines the page lists: those with Affects sleep
  /// on (`NightReasons.listed`). `summary.inputs.items` keeps all of them.
  public let items: [TakenSupplement]
  public let rows: [NightEntryRow]
  public let sexKnown: Bool
}

/// A Recent nights row on Substances: a night out or a marked night.
public struct RecentNight: Sendable, Equatable, Identifiable {
  public let day: String
  public let detail: String
  public var id: String { day }
}

/// An item's late nights for its edit card.
public struct LateNights: Sendable, Equatable {
  public let late: Int
  public let of: Int
}

/// The nights part of getHealth.
struct SleepNights {
  let oura: [Night]
  let nightsOut: [NightInfo]
  /// One night per wake-up day with sleep in it, marked.
  var nights: [Night] { Readiness.sleptNights(oura) }
}

extension Readouts {
  /// One evening's summary, kept current as data arrives.
  public func night(_ day: String) -> Values<NightScreen> {
    let now = now
    return observeValue { db in try Self.night(db, day: day, now: now()) }
  }

  /// An item's edit card: how many of the last 60 nights with recorded
  /// sleep it was late on, and of how many (`NightReasons.lateNights`).
  public func lateNights(_ name: String) -> Values<LateNights> {
    let now = now
    return observeValue { db in try Self.lateNights(db, name: name, now: now()) }
  }

  static func lateNights(_ db: Database, name: String, now: Date) throws -> LateNights {
    let readFrom = try String.fetchOne(
      db,
      sql: """
        SELECT MIN(day) FROM (SELECT day FROM oura_daily WHERE day <= ?
        AND (bedtime_start IS NOT NULL OR total_sleep_s IS NOT NULL OR sleep_score IS NOT NULL) ORDER BY day DESC LIMIT ?)
        """, arguments: [FoodDay.dayKey(now), LateDoses.patternNights])
    guard let readFrom else { return LateNights(late: 0, of: 0) }
    let n = NightReasons.lateNights(name, try marked(db, fromDay: readFrom, now: now).nights)
    return LateNights(late: n.late, of: n.of)
  }

  /// Recent nights on Substances look this far back, at most this many.
  static let recentDays = 30
  static let recentMax = 8

  /// Nights since `fromDay`, from Oura, nights out resolved, marked, each
  /// mark's pattern flag set (`LateDoses.withPatterns`). The flag looks at
  /// the 60 recorded nights before each night, so those are read and marked
  /// too, then left out.
  static func sleepNights(_ db: Database, fromDay: String, now: Date) throws -> SleepNights {
    let readFrom =
      try String.fetchOne(
        db,
        sql: """
          SELECT MIN(day) FROM (SELECT day FROM oura_daily WHERE day < ?
          AND (bedtime_start IS NOT NULL OR total_sleep_s IS NOT NULL OR sleep_score IS NOT NULL) ORDER BY day DESC LIMIT ?)
          """, arguments: [fromDay, LateDoses.patternNights]) ?? fromDay
    let all = try marked(db, fromDay: readFrom, now: now)
    let nightsFrom = parseMs(zonedIso(FoodDay.addDays(fromDay, -2))) ?? 0
    return SleepNights(
      oura: LateDoses.withPatterns(all.oura).filter { $0.day >= fromDay },
      nightsOut: all.nightsOut.filter { (parseMs($0.row.startedAt) ?? 0) >= nightsFrom })
  }

  /// Nights since `fromDay`, from Oura, nights out resolved, marked.
  static func marked(_ db: Database, fromDay: String, now: Date) throws -> SleepNights {
    let oura = try ouraNights(db, fromDay: fromDay)
    // Nights out, resolved from the logs and the sleeps.
    let nightsFrom = zonedIso(FoodDay.addDays(fromDay, -2))
    let rows = try Row.fetchAll(
      db, sql: "SELECT * FROM nights WHERE julianday(started_at) >= julianday(?) ORDER BY julianday(started_at)",
      arguments: [nightsFrom]
    ).map { r in
      NightRow(
        id: r["id"], day: r["day"], startedAt: r["started_at"], endedAt: r["ended_at"], resumedAt: r["resumed_at"],
        endAt: r["end_at"], endSource: r["end_source"], confirmedAt: r["confirmed_at"], noSleep: r["no_sleep"])
    }
    let logs = try logTimes(db, since: nightsFrom)
    let nightsOut = NightsOut.resolve(rows, times: NightTimes(logs: logs, onsets: oura.map(\.onset)), now: epochMs(now))
    let exposures = try exposures(db, since: zonedIso(FoodDay.addDays(fromDay, -1)))
    let settings = try substanceSettings(db).0
    let caffeine = LateDoses.Caffeine(halfLifeH: settings.halfLifeH, nightMg: settings.caffeineFreeLevel.nightMg)
    let marked = Marks.mark(oura, exposures: exposures, nightsOut: nightsOut, caffeine: caffeine)
    // The night after a day marked not logged for substances is unknown: no
    // mark, out of every normal (every reader of nights comes through here).
    let unknown = DayMarks.substanceDays(try dayMarks(db))
    return SleepNights(oura: UnknownNights.apply(marked, evenings: unknown, nightsOut: nightsOut), nightsOut: nightsOut)
  }

  /// Oura's nights since `fromDay`, unmarked.
  static func ouraNights(_ db: Database, fromDay: String) throws -> [Night] {
    try Row.fetchAll(
      db,
      sql: """
        SELECT day, bedtime_start, bedtime_end, latency_s, total_sleep_s, hrv_avg, sleep_score, readiness_score, lowest_hr,
        avg_hr, efficiency, deep_s, rem_s FROM oura_daily WHERE day >= ? ORDER BY day
        """, arguments: [fromDay]
    ).map { r in
      Night.oura(
        day: r["day"], bedtimeStart: r["bedtime_start"], bedtimeEnd: r["bedtime_end"], latencyS: num(r, "latency_s"),
        totalSleepS: num(r, "total_sleep_s"), hrv: num(r, "hrv_avg"), sleepScore: num(r, "sleep_score"),
        readiness: num(r, "readiness_score"), lowestHr: num(r, "lowest_hr"), avgHr: num(r, "avg_hr"),
        efficiency: num(r, "efficiency"), deepS: num(r, "deep_s"), remS: num(r, "rem_s"))
    }
  }

  /// Recent nights out and marked nights, newest first (Substances).
  static func recentNights(_ db: Database, now: Date) throws -> [RecentNight] {
    let today = FoodDay.dayKey(now)
    let sleep = try sleepNights(db, fromDay: FoodDay.addDays(today, -recentDays - 1), now: now)
    let units = NightSummaries.sleepUnits(sleep.nights, sleep.nightsOut)
    let shown = NightSummaries.recent(units, fromDay: FoodDay.addDays(today, -recentDays)).prefix(recentMax)
    // A night after a day marked not logged for substances has no mark: its
    // line lists what was logged (skip-day plan step 4). A night marked for
    // alcohol shows the night's whole drink count, as its summary does, not
    // the mark's 12 hours. Read only when one of either shows.
    func unknown(_ u: SleepUnit) -> Bool { u.sleep?.unknown == true }
    func drank(_ u: SleepUnit) -> Bool { (u.sleep?.mark?.alcoholG ?? 0) >= Marks.alcoholG }
    var logs: (foods: [FoodLog], intake: [IntakeLog])?
    if shown.contains(where: { unknown($0) || drank($0) }) {
      let from = FoodDay.addDays(today, -recentDays - 2)
      logs = (
        try loggedEntries(db, fromDay: from, toDay: today).map(\.foodLog),
        try intakeEntries(db, since: zonedIso(from)).map(\.log)
      )
    }
    return shown.map { unit in
      guard let logs, unknown(unit) || drank(unit) else {
        return RecentNight(day: unit.day, detail: NightSummaries.recentDetail(unit))
      }
      let own = NightSummaries.unitLogs(unit, sleep.nightsOut, foods: logs.foods, intake: logs.intake)
      let inputs = NightSummaries.nightInputs(
        unit: unit, foods: own.foods, intake: own.intake, allFoods: logs.foods, allIntake: logs.intake, body: nil)
      if !unknown(unit) { return RecentNight(day: unit.day, detail: NightSummaries.recentDetail(unit, drinks: inputs.alcohol?.drinks)) }
      return RecentNight(day: unit.day, detail: UnknownNights.recentDetail(nightOut: !unit.nightsOut.isEmpty, inputs: inputs))
    }
  }

  /// Food entries on food days in [from, to], with their items (getFoodEntries).
  static func loggedEntries(_ db: Database, fromDay: String, toDay: String) throws -> [LoggedEntry] {
    try loggedEntries(db, where: "day >= ? AND day <= ?", arguments: [fromDay, toDay])
  }

  /// One evening's summary.
  static func night(_ db: Database, day: String, now: Date) throws -> NightScreen {
    let today = FoodDay.dayKey(now)
    let health = try health(db, fromDay: FoodDay.addDays(day, -(NightOutcomes.baselineDays + 1)), now: now)
    let entries = try loggedEntries(db, fromDay: FoodDay.addDays(day, -29), toDay: FoodDay.addDays(day, 2))
    let intakeUntil = epochMs(FoodDay.instant(FoodDay.addDays(day, 3), 0, 0))
    let intake = try intakeEntries(db, since: zonedIso(FoodDay.addDays(day, -1)))
      .filter { (parseMs($0.takenAt) ?? 0) < intakeUntil }
    let sets = try deloadSets(db, from: zonedIso(FoodDay.addDays(day, -44)), to: zonedIso(FoodDay.addDays(day, 5)))
    let profile = try profileBasics(db)
    let sex = profile.sex
    let weight = Bac.trendWeight(try weightPoints(db), day)
    var servings: [String: Double] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT id, serving FROM foods WHERE substance = 'supplement'") {
      if let s = num(r, "serving"), s != 0 { servings[r["id"]] = s }
    }
    let summary = NightSummaries.summary(
      day: day, nights: health.nights, nightsOut: health.nightsOut, steps: health.stepsByDay, foods: entries.map(\.foodLog),
      // Next-day food: none from a day marked not logged for food.
      dayFoods: DayMarks.counted(entries, day: \.day, without: try foodMarkedDays(db)).map { e in
        DayFood(
          day: e.day, items: e.items.map { .init(abv: $0.abv, substance: $0.substance, kcal100: $0.per100.kcal, grams: $0.grams) })
      }, intake: intake.map(\.log), sets: sets,
      body: sex.flatMap { s in weight.map { Bac.Body(sex: s, weightKg: $0, heightCm: profile.heightCm) } }, today: today,
      foodToday: NightsOut.foodDayOf(epochMs(now), NightsOut.windows(health.nightsOut)), servings: servings,
      halfLifeH: try substanceSettings(db).0.halfLifeH, substancesNotLogged: DayMarks.substanceDays(try dayMarks(db)))
    let affectsSleep = Set(try supplementSwitches(db).sleepHours.keys)
    let rows =
      summary.map { nightEntries($0.unit, health.nightsOut, entries, intake, servings: servings, affectsSleep: affectsSleep) } ?? []
    return NightScreen(
      day: day, summary: summary, items: NightReasons.listed(summary?.inputs.items ?? [], affectsSleep: affectsSleep), rows: rows,
      sexKnown: sex != nil)
  }

  /// The night's drinks, caffeine, nicotine and supplement entries, oldest
  /// first; a supplement only with Affects sleep on (`NightReasons.listed`).
  static func nightEntries(
    _ unit: SleepUnit, _ nightsOut: [NightInfo], _ entries: [LoggedEntry], _ intake: [IntakeEntry], servings: [String: Double],
    affectsSleep: Set<String>
  ) -> [NightEntryRow] {
    func listed(_ substance: String?, _ name: String) -> Bool {
      substance == "supplement" && NightReasons.isListed(name, affectsSleep: affectsSleep)
    }
    let own = NightSummaries.unitLogs(unit, nightsOut, foods: entries, eatenAt: \.eatenAt, intake: intake, takenAt: \.takenAt)
    let food = own.foods.filter { e in
      e.items.contains { $0.abv != nil || Exposures.itemCaffeineMg($0.logItem) > 0 || listed($0.substance, $0.name) }
    }.map { e -> NightEntryRow in
      let items = e.items.map(\.logItem)
      let g = Alcohol.itemsAlcoholG(items.map { AlcoholItem(grams: $0.grams, unit: $0.unit, abv: $0.abv, serving: $0.serving) })
      let mg = items.reduce(0) { $0 + Exposures.itemCaffeineMg($1) }
      let ml = e.items.reduce(0) { $0 + ($1.unit == "ml" ? $1.grams : 0) }
      let doses = e.items.filter { listed($0.substance, $0.name) }.reduce(0) {
        $0 + NightSummaries.foodDoses(grams: $1.grams, foodId: $1.foodId, servings: servings)
      }
      let detail = [
        ml > 0 ? "\(Format.metric(ml)) ml" : nil,
        g > 0 ? "\(Format.num(g, 1)) g alcohol" : nil,
        mg > 0 ? "\(Format.metric(mg)) mg caffeine" : nil,
        doses > 0 ? "\(Format.kg(doses)) dose\(doses == 1 ? "" : "s")" : nil,
      ].compactMap { $0 }.joined(separator: ", ")
      return NightEntryRow(kind: .food, entryId: e.id, at: e.eatenAt!, name: e.name, detail: detail)
    }
    let taken = own.intake.filter { $0.substance != "supplement" || listed($0.substance, $0.name) }.map { e -> NightEntryRow in
      let detail: String
      if e.substance == "supplement" {
        detail = Format.doseText(dose: e.dose, strength: e.strength, strengthUnit: e.strengthUnit)
      } else if e.unit == Intake.mgUnit {
        detail = "\(Format.metric(e.dose)) mg"
      } else {
        let mg = Intake.amount(e.log, e.substance)
        detail = Intake.countDetail(dose: e.dose, unit: e.unit, mg: mg)
      }
      return NightEntryRow(kind: .intake, entryId: e.id, at: e.takenAt, name: e.name, detail: detail)
    }
    return (food + taken).enumerated().sorted { a, b in
      let (x, y) = (parseMs(a.1.at) ?? 0, parseMs(b.1.at) ?? 0)
      return x != y ? x < y : a.0 < b.0
    }.map(\.1)
  }
}
