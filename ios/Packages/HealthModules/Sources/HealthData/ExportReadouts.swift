// Food → Export's data (step 8c): the entries with
// nightInputsByDay, read from the phone's database.
import Foundation
import GRDB
import HealthCore

extension Readouts {
  static func exportEntry(_ e: LoggedEntry) -> ExportEntry {
    ExportEntry(
      day: e.day, name: e.name, eatenAt: e.eatenAt, createdAt: e.createdAt, fromSavedMeal: e.mealId != nil, routine: e.routine,
      items: e.items.map {
        ExportItem(
          name: $0.name, grams: $0.grams, unit: $0.unit, per100: $0.per100, micros100: $0.micros100, abv: $0.abv,
          substance: $0.substance, serving: $0.serving, brand: $0.brand)
      })
  }

  static func exportTargets(_ db: Database) throws -> ExportTargets {
    let r = try Row.fetchOne(db, sql: "SELECT daily_kcal, weekly_kcal, daily_protein_g, deficit_kcal FROM nutrition_targets LIMIT 1")
    return ExportTargets(
      dailyKcal: r.flatMap { num($0, "daily_kcal") }, weeklyKcal: r.flatMap { num($0, "weekly_kcal") },
      dailyProteinG: r.flatMap { num($0, "daily_protein_g") },
      deficitKcal: r.flatMap { num($0, "deficit_kcal") } ?? Double(FoodTargets.defaultDeficit))
  }

  static func exportDoc(_ db: Database, from: String, to: String, now: Date) throws -> ExportDoc {
    let last = FoodDay.addDays(to, 1)
    // A day before and after the range: each night's inputs reach back to the
    // evening before and forward past midnight (the export keeps the range).
    let entries = try loggedEntries(db, fromDay: FoodDay.addDays(from, -1), toDay: last)
    let health = try health(db, fromDay: from, now: now)
    let r = FoodDay.rolloverHours
    let intakeEnd = epochMs(FoodDay.instant(FoodDay.addDays(to, 2), r, 0))
    let intake = try intakeEntries(db, since: zonedIso(FoodDay.addDays(from, -1)))
      .filter { (parseMs($0.takenAt) ?? .infinity) < intakeEnd }
    let start = epochMs(FoodDay.instant(from, r, 0))
    let end = epochMs(FoodDay.instant(last, r, 0))

    var input = ExportInput(from: from, to: to, targets: try exportTargets(db))
    input.generatedAt = now
    input.oura = try Row.fetchAll(
      db,
      sql: """
        SELECT day, steps, active_kcal, activity_score, sleep_score, readiness_score, hrv_avg, lowest_hr, total_sleep_s, deep_s,
        rem_s, efficiency, bedtime_start, bedtime_end FROM oura_daily WHERE day >= ? AND day <= ? ORDER BY day
        """, arguments: [from, last]
    ).map { r in
      var o = ExportOura(day: r["day"])
      (o.steps, o.activeKcal, o.activityScore) = (num(r, "steps"), num(r, "active_kcal"), num(r, "activity_score"))
      (o.sleepScore, o.readiness, o.hrvAvg, o.lowestHr) = (num(r, "sleep_score"), num(r, "readiness_score"), num(r, "hrv_avg"), num(r, "lowest_hr"))
      (o.totalSleepS, o.deepS, o.remS, o.efficiency) = (num(r, "total_sleep_s"), num(r, "deep_s"), num(r, "rem_s"), num(r, "efficiency"))
      (o.bedtimeStart, o.bedtimeEnd) = (r["bedtime_start"], r["bedtime_end"])
      return o
    }
    input.intake = intake.filter { e in parseMs(e.takenAt).map { $0 >= start && $0 < end } ?? false }.map { e in
      ExportIntakeEntry(
        takenAt: e.takenAt, substance: e.substance, name: e.name, dose: e.dose, unit: e.unit, strength: e.strength,
        strengthUnit: e.strengthUnit, content: e.content, routine: e.routine)
    }
    input.nightsOut = health.nightsOut.filter { $0.row.day >= from && $0.row.day <= to }.map {
      ExportNightOutInput(day: $0.row.day, startedAt: $0.row.startedAt, endedAt: $0.end?.at, endSource: $0.end?.source, noSleep: $0.row.noSleep)
    }
    input.nightInputs = try nightInputsByDay(db, from: from, to: to, health: health, entries: entries, intake: intake)
    input.caffeineHalfLifeH = try substanceSettings(db).0.halfLifeH
    input.foodDayMarks = try Row.fetchAll(
      db, sql: "SELECT day, status FROM food_day_marks WHERE day >= ? AND day <= ? ORDER BY day", arguments: [from, to]
    ).map { FoodDayMarkRow(day: $0["day"], status: ($0["status"] as String) == "fasted" ? .fasted : .notLogged) }
    input.dayMarks = try dayMarks(db).filter { $0.day >= from && $0.day <= to }

    return Export.build(entries.filter { $0.day >= from && $0.day <= to }.map(exportEntry), input)
  }

  /// nightInputsByDay: each evening in [from, to] that has a sleep, its inputs and whether it was marked.
  static func nightInputsByDay(
    _ db: Database, from: String, to: String, health: HealthActivity, entries: [LoggedEntry], intake: [IntakeEntry]
  ) throws -> [String: ExportNightAfter] {
    let foods = entries.map(\.foodLog)
    let logs = intake.map(\.log)
    let profile = try profileBasics(db)
    let sex = profile.sex
    let weights = try weightPoints(db)
    let halfLifeH = try substanceSettings(db).0.halfLifeH
    var servings: [String: Double] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT id, serving FROM foods WHERE substance = 'supplement'") {
      if let s = num(r, "serving"), s != 0 { servings[r["id"]] = s }
    }
    var out: [String: ExportNightAfter] = [:]
    for unit in NightSummaries.sleepUnits(health.nights, health.nightsOut) {
      guard let sleep = unit.sleep, !unit.noSleep, unit.day >= from, unit.day <= to, out[unit.day] == nil else { continue }
      let own = NightSummaries.unitLogs(unit, health.nightsOut, foods: foods, intake: logs)
      let weight = Bac.trendWeight(weights, unit.day)
      out[unit.day] = ExportNightAfter(
        marked: sleep.mark != nil, sleepOnset: unit.onset.map { isoString(ms: $0) },
        inputs: NightSummaries.nightInputs(
          unit: unit, foods: own.foods, intake: own.intake, allFoods: foods, allIntake: logs,
          body: sex.flatMap { s in weight.map { Bac.Body(sex: s, weightKg: $0, heightCm: profile.heightCm) } },
          servings: servings, halfLifeH: halfLifeH))
    }
    return out
  }
}

extension LocalDatabase {
  /// Food → Export: the range's document, from the phone's copy.
  public func exportDoc(from: String, to: String, now: Date = Date()) async throws -> ExportDoc {
    try await writer.read { try Readouts.exportDoc($0, from: from, to: to, now: now) }
  }

  /// Copy this meal as JSON: the entry alone.
  public func exportMeal(id: String, now: Date = Date()) throws -> ExportDoc? {
    try writer.read { db in
      guard let e = try Readouts.loggedEntries(db, where: "id = ?", arguments: [id]).first else { return nil }
      var input = ExportInput(from: e.day, to: e.day, targets: try Readouts.exportTargets(db))
      input.generatedAt = now
      input.caffeineHalfLifeH = try Readouts.substanceSettings(db).0.halfLifeH
      return Export.build([Readouts.exportEntry(e)], input)
    }
  }
}
