// What can make a night late, read from the local database for the marks
// (`Marks.mark` in `sleepNights`; the rule: HealthCore LateDoses.swift):
// alcohol, caffeine and nicotine logs, and each dose of an item switched to
// affect sleep, with its settings. And As needed's status lines from the
// same doses.
import Foundation
import GRDB
import HealthCore

extension Readouts {
  /// The one place an item's settings enter the exposures, by
  /// supplementKey: its hours, half-life and effect as its edit card saved
  /// them (items sharing a name: `SupplementSwitches.of`).
  static func lateItems(_ db: Database) throws -> [String: LateDoses.Item] {
    let s = try supplementSwitches(db)
    return Dictionary(
      uniqueKeysWithValues: s.sleepHours.map { key, hours in
        (key, LateDoses.Item(hours: hours, halfLifeHours: s.halfLives[key], effect: s.positive.contains(key) ? .positive : .negative))
      })
  }

  /// Every log that can make a sleep after `since` late. The read starts the
  /// longest look-back earlier (an item's 5 half-lives, caffeine's 24 h,
  /// alcohol's 12 h, a nicotine product's hours), so the first night's doses
  /// are all there.
  static func exposures(_ db: Database, since: String) throws -> [Exposure] {
    let items = try lateItems(db)
    let nicotineMax = try Double.fetchOne(
      db, sql: "SELECT MAX(affects_sleep_hours) FROM intake_products WHERE substance = 'nicotine'")
    let back = ([Marks.alcoholHours, CaffeineClearance.windowHours, Marks.nicotineHours, nicotineMax ?? 0]
      + items.values.map { LateDoses.lookBack(hours: $0.hours, halfLifeHours: $0.halfLifeHours) }).max()!
    let from = isoString(ms: (parseMs(since) ?? 0) - back * Stats.hourMs)
    return try foodExposures(db, from: from) + intakeExposures(db, from: from) + itemExposures(db, from: from, items: items)
  }

  /// Food entries with alcohol or caffeine, one exposure each.
  static func foodExposures(_ db: Database, from: String) throws -> [Exposure] {
    var entries: [String: (at: String, alcohol: [AlcoholItem], caffeineMg: Double)] = [:]
    var order: [String] = []
    // LIKE only narrows the rows (it also matches a name); the mg are worked out below.
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT e.id, e.eaten_at, i.grams, i.unit, i.abv, i.serving, i.micros_100
        FROM food_entries e JOIN food_entry_items i ON i.entry_id = e.id
        WHERE (i.abv > 0 OR i.micros_100 LIKE '%caffeine%') AND e.eaten_at IS NOT NULL
        AND julianday(e.eaten_at) >= julianday(?) ORDER BY julianday(e.eaten_at)
        """, arguments: [from])
    {
      let id: String = r["id"]
      if entries[id] == nil {
        entries[id] = (r["eaten_at"], [], 0)
        order.append(id)
      }
      let grams: Double = r["grams"]
      let unit: String = r["unit"] ?? "g"
      if let abv = num(r, "abv"), abv > 0 {
        entries[id]!.alcohol.append(AlcoholItem(grams: grams, unit: unit, abv: abv, serving: num(r, "serving")))
      }
      entries[id]!.caffeineMg += Exposures.itemCaffeineMg(
        FoodLog.Item(grams: grams, unit: unit, abv: nil, serving: nil, micros: microList(r["micros_100"])))
    }
    return order.compactMap { id in
      let e = entries[id]!
      let g = Alcohol.itemsAlcoholG(e.alcohol)
      guard g > 0 || e.caffeineMg > 0 else { return nil }
      return Exposure(at: e.at, alcoholG: g, drinks: Alcohol.itemsDrinks(e.alcohol), nicotine: 0, caffeineMg: e.caffeineMg)
    }
  }

  /// Caffeine and nicotine from the intake log; nicotine with its product's
  /// hours, the default when it has none or was deleted.
  static func intakeExposures(_ db: Database, from: String) throws -> [Exposure] {
    try Row.fetchAll(
      db,
      sql: """
        SELECT e.substance, e.taken_at, e.dose, e.content, p.affects_sleep_hours
        FROM intake_entries e LEFT JOIN intake_products p ON p.id = e.product_id
        WHERE e.substance IN ('caffeine', 'nicotine') AND julianday(e.taken_at) >= julianday(?) ORDER BY julianday(e.taken_at)
        """, arguments: [from]
    ).compactMap { r in
      let at: String = r["taken_at"]
      let dose: Double = r["dose"]
      if (r["substance"] as String) == "nicotine" {
        return Exposure(at: at, alcoholG: 0, drinks: 0, nicotine: dose, hours: num(r, "affects_sleep_hours") ?? Marks.nicotineHours)
      }
      let log = IntakeLog(substance: "caffeine", dose: dose, content: microList(r["content"]), takenAt: at)
      let mg = Intake.amount(log, "caffeine") ?? 0
      return mg > 0 ? Exposure(at: at, alcoholG: 0, drinks: 0, nicotine: 0, caffeineMg: mg) : nil
    }
  }

  /// Each dose of an item switched to affect sleep, by name as Supplements
  /// and sleep groups logs, with its usual doses (a food's: its amount in doses).
  static func itemExposures(_ db: Database, from: String, items: [String: LateDoses.Item]) throws -> [Exposure] {
    if items.isEmpty { return [] }
    var servings: [String: Double] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT id, serving FROM foods WHERE substance = 'supplement' AND serving IS NOT NULL") {
      if let s = num(r, "serving"), s != 0 { servings[r["id"]] = s }
    }
    return try Row.fetchAll(
      db,
      sql: """
        SELECT name, at, dose, grams, food_id FROM (
          SELECT name, taken_at AS at, dose, NULL AS grams, NULL AS food_id FROM intake_entries
          WHERE substance = 'supplement' AND julianday(taken_at) >= julianday(?)
          UNION ALL
          SELECT i.name, e.eaten_at AS at, NULL AS dose, i.grams, i.food_id FROM food_entry_items i JOIN food_entries e ON e.id = i.entry_id
          WHERE i.substance = 'supplement' AND e.eaten_at IS NOT NULL AND julianday(e.eaten_at) >= julianday(?))
        ORDER BY julianday(at)
        """, arguments: [from, from]
    ).compactMap { r in
      let name: String = r["name"]
      guard let item = items[NightSummaries.supplementKey(name)] else { return nil }
      let doses = num(r, "dose") ?? NightSummaries.foodDoses(grams: num(r, "grams") ?? 0, foodId: r["food_id"], servings: servings)
      return Exposure(
        at: r["at"], alcoholG: 0, drinks: 0, nicotine: 0, substance: name, hours: item.hours, doses: doses,
        halfLifeHours: item.halfLifeHours, effect: item.effect)
    }
  }

  /// As needed's status lines (late doses plan step 5), by supplementKey:
  /// for each item switched to affect sleep, from when a dose counts as late
  /// before tonight's usual bedtime, its doses counted as the marks count
  /// them (`itemExposures`). None without a usual bedtime (SleepRegularity
  /// over the nights Insights reads, the same 14).
  static func lateLines(_ db: Database, now: Date, foodDay: String) throws -> [String: String] {
    let items = try lateItems(db)
    guard !items.isEmpty else { return [:] }
    let today = FoodDay.dayKey(now)
    let nights = Readiness.sleptNights(try ouraNights(db, fromDay: FoodDay.addDays(today, -SleepRegularity.windowDays + 1)))
    guard let bed = SleepRegularity.compute(nights, today: today)?.avgBed else { return [:] }
    let bedtime = LateDoses.tonightBedtime(foodDay: foodDay, bedMinutes: bed)
    let back = items.values.map { LateDoses.lookBack(hours: $0.hours, halfLifeHours: $0.halfLifeHours) }.max()!
    var taken: [String: [(at: Double, doses: Double)]] = [:]
    for e in try itemExposures(db, from: isoString(ms: bedtime - back * Stats.hourMs), items: items) {
      guard let name = e.substance, let t = parseMs(e.at) else { continue }
      taken[NightSummaries.supplementKey(name), default: []].append((at: t, doses: e.doses))
    }
    var out: [String: String] = [:]
    for (key, item) in items { out[key] = LateDoses.statusLine(bedtime: bedtime, item: item, taken: taken[key] ?? []) }
    return out
  }
}
