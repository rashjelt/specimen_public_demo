// The Substances tab's and the Library's reads from the local database
// (SubstanceReadouts.swift has the types): the settings, the products and
// logs, every night out resolved as getHealth does, and the logged food
// entries with their items.
import Foundation
import GRDB
import HealthCore

extension Readouts {
  public func substancesHome() -> Values<SubstancesHome> {
    let now = now
    return observeValue { db in try Self.substancesHome(db, now: now()) }
  }

  public func substanceLibrary() -> Values<SubstanceLibrary> {
    observeValue { db in try Self.substanceLibrary(db) }
  }

  /// Logs on Substances look this far back.
  static let substanceWindowMs = 36 * Stats.hourMs
  /// The latest night counts while it started this recently.
  static let recentNightMs = 48 * Stats.hourMs

  static func substanceSettings(_ db: Database) throws -> (SubstanceSettings, Double?) {
    guard
      let r = try Row.fetchOne(
        db,
        sql: """
          SELECT show_caffeine, show_nicotine, show_night_out, supplement_daily, alcohol_on_substances, show_supplements,
            caffeine_half_life_h, caffeine_free_level, caffeine_half_life_source, caffeine_half_life_own_h
          FROM profile LIMIT 1
          """)
    else { return (SubstanceSettings(), nil) }
    return (
      SubstanceSettings(
        caffeine: r["show_caffeine"], nicotine: r["show_nicotine"], nightOut: r["show_night_out"],
        dailyList: r["supplement_daily"], alcoholOnSubstances: r["alcohol_on_substances"], supplements: r["show_supplements"],
        caffeineFreeLevel: (r["caffeine_free_level"] as String?).flatMap(CaffeineLevel.init(rawValue:)) ?? .normal,
        halfLifeSource: (r["caffeine_half_life_source"] as String?).flatMap(HalfLifeSource.init(rawValue:)) ?? .nights,
        ownHalfLifeH: num(r, "caffeine_half_life_own_h"), fittedHalfLifeH: num(r, "caffeine_half_life_h")),
      num(r, "caffeine_half_life_h")
    )
  }

  /// Every supplement's switches, from Library items and supplement foods
  /// (deleted ones too: their logs stay).
  static func supplementSwitches(_ db: Database) throws -> SupplementSwitches {
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT name, affects_sleep_hours, half_life_hours, sleep_effect, in_insights FROM intake_products WHERE substance = 'supplement'
        UNION ALL SELECT name, affects_sleep_hours, half_life_hours, sleep_effect, in_insights FROM foods WHERE substance = 'supplement'
        """)
    return SupplementSwitches.of(
      rows.map {
        (
          name: $0["name"], sleepHours: num($0, "affects_sleep_hours"), halfLife: num($0, "half_life_hours"),
          positive: ($0["sleep_effect"] as String?) == LoggedInput.positiveSleepEffect, inInsights: $0["in_insights"]
        )
      })
  }

  static func intakeProducts(_ db: Database) throws -> [IntakeProduct] {
    try Row.fetchAll(db, sql: "SELECT * FROM intake_products ORDER BY position, name").map { r in
      IntakeProduct(
        id: r["id"], substance: r["substance"], name: r["name"], unit: r["unit"], defaultDose: r["default_dose"],
        content: microList(r["content"]), strength: num(r, "strength"), strengthUnit: r["strength_unit"], archived: r["archived"],
        position: r["position"], deletedAt: r["deleted_at"],
        affectsSleepHours: num(r, "affects_sleep_hours"), inInsights: r["in_insights"],
        halfLifeHours: num(r, "half_life_hours"), sleepEffect: r["sleep_effect"])
    }
  }

  static func intakeEntries(_ db: Database, since: String) throws -> [IntakeEntry] {
    try Row.fetchAll(
      db, sql: "SELECT * FROM intake_entries WHERE julianday(taken_at) >= julianday(?) ORDER BY julianday(taken_at), id",
      arguments: [since]
    ).map { r in
      IntakeEntry(
        id: r["id"], substance: r["substance"], productId: r["product_id"], name: r["name"], unit: r["unit"], dose: r["dose"],
        content: microList(r["content"]), strength: num(r, "strength"), strengthUnit: r["strength_unit"], takenAt: r["taken_at"],
        routine: r["routine"])
    }
  }

  /// Every night out, resolved against the logs and the sleeps (getHealth's
  /// nightsOut), oldest first. Only the sleeps' onsets are needed.
  /// `startedSince` (ms) keeps only the nights started since then, and
  /// reads only the logs and sleeps they need.
  static func nightsOut(_ db: Database, now: Date, startedSince: Double? = nil) throws -> [NightInfo] {
    let filter = startedSince == nil ? "" : "WHERE julianday(started_at) >= julianday(?)"
    let rows = try Row.fetchAll(
      db, sql: "SELECT * FROM nights \(filter) ORDER BY julianday(started_at), id",
      arguments: StatementArguments(startedSince.map { [isoString(ms: $0)] } ?? [])
    ).map { r in
      NightRow(
        id: r["id"], day: r["day"], startedAt: r["started_at"], endedAt: r["ended_at"], resumedAt: r["resumed_at"],
        endAt: r["end_at"], endSource: r["end_source"], confirmedAt: r["confirmed_at"], noSleep: r["no_sleep"])
    }
    guard let first = rows.first else { return [] }
    let fromDay = FoodDay.addDays(first.day, -1)
    let since = zonedIso(FoodDay.addDays(fromDay, -1))
    let onsets: [String?] = try Row.fetchAll(
      db, sql: "SELECT day, bedtime_start, latency_s FROM oura_daily WHERE day >= ? AND bedtime_start IS NOT NULL",
      arguments: [fromDay]
    ).map { r in
      Night.oura(
        day: r["day"], bedtimeStart: r["bedtime_start"], bedtimeEnd: nil, latencyS: num(r, "latency_s"), totalSleepS: nil,
        hrv: nil, sleepScore: nil, readiness: nil, lowestHr: nil, avgHr: nil, efficiency: nil, deepS: nil, remS: nil
      ).onset
    }
    let logs = try logTimes(db, since: since)
    return NightsOut.resolve(rows, times: NightTimes(logs: logs, onsets: onsets), now: epochMs(now))
  }

  static func substancesHome(_ db: Database, now: Date) throws -> SubstancesHome {
    let (settings, halfLife) = try substanceSettings(db)
    let nowMs = epochMs(now)
    let since = isoString(ms: nowMs - substanceWindowMs)
    let nights = try nightsOut(db, now: now)
    let latest = nights.last { (parseMs($0.row.startedAt) ?? 0) >= nowMs - recentNightMs }
    let entries = try loggedEntries(db, eatenSince: since)
    var home = SubstancesHome(
      settings: settings, caffeineHalfLifeH: halfLife,
      foods: try foodItems(db, where: "substance IS NOT NULL AND NOT archived"),
      products: try intakeProducts(db).filter { !$0.archived },
      foodLogs: entries, intakeLogs: try intakeEntries(db, since: since), night: latest, windows: NightsOut.windows(nights),
      routine: try routineData(db))
    if settings.nightOut { home.recent = try recentNights(db, now: now) }
    if settings.supplements { home.lateLines = try lateLines(db, now: now, foodDay: home.today(now: now)) }
    return home
  }

  /// Food entries eaten since `since`, with their items.
  static func loggedEntries(_ db: Database, eatenSince since: String) throws -> [LoggedEntry] {
    try loggedEntries(db, where: "eaten_at IS NOT NULL AND julianday(eaten_at) >= julianday(?)", arguments: [since])
  }

  /// Food entries matching `filter`, with their items, in logging order.
  static func loggedEntries(_ db: Database, where filter: String, arguments: StatementArguments) throws -> [LoggedEntry] {
    let rows = try Row.fetchAll(
      db, sql: "SELECT * FROM food_entries WHERE \(filter) ORDER BY julianday(created_at), id", arguments: arguments)
    let ids = rows.map { $0["id"] as String }
    var items: [String: [LoggedItem]] = [:]
    if !ids.isEmpty {
      let marks = Array(repeating: "?", count: ids.count).joined(separator: ",")
      for r in try Row.fetchAll(
        db, sql: "SELECT * FROM food_entry_items WHERE entry_id IN (\(marks)) ORDER BY position, id",
        arguments: StatementArguments(ids))
      {
        items[r["entry_id"], default: []].append(
          LoggedItem(
            id: r["id"], foodId: r["food_id"], name: r["name"], grams: r["grams"], per100: per100(r), unit: r["unit"] ?? "g",
            micros100: microList(r["micros_100"]), abv: r["abv"], substance: r["substance"], serving: r["serving"]))
      }
    }
    return rows.map { r in
      let id: String = r["id"]
      return LoggedEntry(
        id: id, day: r["day"], name: r["name"], mealId: r["meal_id"], eatenAt: r["eaten_at"], createdAt: r["created_at"],
        routine: r["routine"], items: items[id] ?? [])
    }
  }

  static func substanceLibrary(_ db: Database) throws -> SubstanceLibrary {
    let foods = try foodItems(db, where: "substance IS NOT NULL")
    var deleted: [String: String] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT id, deleted_at FROM foods WHERE archived AND deleted_at IS NOT NULL") {
      deleted[r["id"]] = r["deleted_at"]
    }
    let products = try intakeProducts(db)
    for p in products where p.archived { if let d = p.deletedAt { deleted[p.id] = d } }
    return SubstanceLibrary(
      foods: foods, products: products, deletedAt: deleted, settings: try substanceSettings(db).0, routine: try routineData(db))
  }
}
