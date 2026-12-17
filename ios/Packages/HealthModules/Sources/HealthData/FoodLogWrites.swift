// Food's logs (split from FoodWrites.swift to keep it short): a log, its
// edit, its time and its delete. Each body is a static function on an open
// write, so an action that also saves a meal or a suggestion runs in one
// transaction (docs/audit-save-failures-plan.md step 2; joint actions:
// JointWrites.swift).
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// The meal time a new log gets: today's
  /// food day takes the chosen time rounded to the half hour, else the
  /// default (next :00 or :30, never past 03:30); a past day none.
  public static func eatenAtFor(day: String, chosen: Date?, now: Date, nights: [NightWindow] = []) -> String? {
    let t = now.timeIntervalSince1970 * 1000
    // During a night out its day runs on past 04:00 (no 03:30 cap).
    let night = day != FoodDay.foodDayKey(now) ? nights.filter { $0.day == day } : []
    func inNight(_ ms: Double) -> Bool { night.contains { ms >= $0.start && ms < ($0.end ?? $0.start + 30 * Stats.hourMs) } }
    func dayOf(_ ms: Double) -> String { inNight(ms) ? day : FoodDay.foodDayKey(dateFromMs(ms)) }
    guard day == dayOf(t) else { return nil }
    if let chosen, dayOf(chosen.timeIntervalSince1970 * 1000) == day {
      return isoString(ms: FoodDay.roundToHalfHour(ms: chosen.timeIntervalSince1970 * 1000))
    }
    return isoString(ms: FoodDay.defaultMealTime(nowMs: t, openEnd: inNight(t)))
  }

  /// write_food_entry_items: the items replaced by `items` (ids kept),
  /// each a snapshot of its ingredient's label, or of the label (and
  /// serving) the entry already had for that ingredient, so a log kept by
  /// "Only new logs" keeps it; each ingredient's default amount set to
  /// what was logged.
  static func writeEntryItems(_ db: Database, userId: String, entryId: String, items: [MealItemInput], now: Date) throws {
    let stamp = Stored.iso(now)
    var kept: [String: Row] = [:]
    for r in try Row.fetchAll(
      db, sql: "SELECT * FROM food_entry_items WHERE entry_id = ? AND food_id IS NOT NULL", arguments: [entryId])
    {
      kept[r["food_id"]] = r
    }
    let old = try String.fetchAll(db, sql: "SELECT id FROM food_entry_items WHERE entry_id = ?", arguments: [entryId])
    let keep = Set(items.map(\.id))
    for id in old where !keep.contains(id) {
      try db.execute(sql: "DELETE FROM food_entry_items WHERE id = ?", arguments: [id])
    }
    for (i, item) in items.enumerated() {
      guard let f = try Row.fetchOne(db, sql: "SELECT * FROM foods WHERE id = ?", arguments: [item.food_id]) else {
        throw InputError(description: "A food in this meal no longer exists")
      }
      let existing = try Row.fetchOne(db, sql: "SELECT change_xid FROM food_entry_items WHERE id = ?", arguments: [item.id])
      let k = kept[item.food_id]
      let serving: Double? = (k?["serving"] as Double?) ?? f["serving"]
      let label = k ?? f
      let micros: String = k?["micros_100"] ?? f["micros"]
      try db.execute(
        sql: """
          INSERT OR REPLACE INTO food_entry_items (id, user_id, entry_id, food_id, position, name, grams, kcal_100g, protein_100g,
            carbs_100g, fat_100g, fiber_100g, unit, micros_100, abv, substance, serving, brand, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          """,
        arguments: [
          item.id, userId, entryId, item.food_id, i, label["name"] as String, item.grams, label["kcal_100g"] as Double,
          label["protein_100g"] as Double, label["carbs_100g"] as Double, label["fat_100g"] as Double,
          label["fiber_100g"] as Double?, label["unit"] as String, micros, label["abv"] as Double?,
          label["substance"] as String?, serving, label["brand"] as String?, stamp,
          (existing?["change_xid"] as Int64?) ?? 0,
        ])
    }
    for item in items {
      try db.execute(sql: "UPDATE foods SET default_grams = ? WHERE id = ?", arguments: [item.grams, item.food_id])
    }
  }

  /// A new log and its items. `saveAsMeal`: the meal's id, saved first
  /// with the same items (fresh child ids), for "Log & save as meal".
  static func insertEntry(
    _ db: Database, userId: String, id: String, day: String, name: String, mealId: String?, eatenAt: String?, routine: String?,
    items: [MealItemInput], saveAsMeal: Bool, now: Date
  ) throws {
    let items = try FoodChecks.items(items)
    if saveAsMeal, let mealId {
      try writeMeal(
        db, userId: userId, id: mealId, name: name, items: items.map { MealItemInput(foodId: $0.food_id, grams: $0.grams) }, now: now)
    }
    let stamp = Stored.iso(now)
    try db.execute(
      sql: """
        INSERT INTO food_entries (id, user_id, day, name, meal_id, eaten_at, created_at, routine, updated_at, change_xid)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
        """, arguments: [id, userId, day, name, mealId, eatenAt, stamp, routine, stamp])
    try writeEntryItems(db, userId: userId, entryId: id, items: items, now: now)
  }

  /// Logs a meal or ingredients to a food day. `saveAsMeal` first saves
  /// the meal (new, or the given `mealId` updated), for "Log & save as
  /// meal", in the same transaction. Returns the entry's id.
  @discardableResult
  public func logEntry(
    day: String, name: String, mealId: String?, items: [MealItemInput], chosenTime: Date? = nil, routine: String? = nil,
    saveAsMeal: Bool = false, nights: [NightWindow] = [], exactAt: String? = nil, now: Date = Date()
  ) throws -> String {
    if items.isEmpty { throw InputError(description: "Nothing to log") }
    let cleanName = try FoodChecks.text(name, 200, "Name")
    let meal = saveAsMeal ? mealId ?? UUID().uuidString.lowercased() : mealId
    let id = UUID().uuidString.lowercased()
    let eatenAt = exactAt ?? Self.eatenAtFor(day: day, chosen: chosenTime, now: now, nights: nights)
    let userId = userId
    try writer.write { db in
      try Self.insertEntry(
        db, userId: userId, id: id, day: day, name: cleanName, mealId: meal, eatenAt: eatenAt, routine: routine, items: items,
        saveAsMeal: saveAsMeal, now: now)
    }
    return id
  }

  /// A logged meal's name and items (logged amounts as typed, labels
  /// re-snapshotted). No items left deletes it.
  static func updateEntry(_ db: Database, userId: String, id: String, name: String, items: [MealItemInput], now: Date) throws {
    if items.isEmpty { return try deleteEntry(db, id: id) }
    let items = try FoodChecks.items(items)
    try db.execute(sql: "UPDATE food_entries SET name = ?, updated_at = ? WHERE id = ?", arguments: [name, Stored.iso(now), id])
    try writeEntryItems(db, userId: userId, entryId: id, items: items, now: now)
  }

  public func updateEntry(id: String, name: String, items: [MealItemInput], now: Date = Date()) throws {
    let cleanName = try items.isEmpty ? name : FoodChecks.text(name, 200, "Name")
    let userId = userId
    try writer.write { db in try Self.updateEntry(db, userId: userId, id: id, name: cleanName, items: items, now: now) }
  }

  static func deleteEntry(_ db: Database, id: String) throws {
    try db.execute(sql: "DELETE FROM food_entry_items WHERE entry_id = ?", arguments: [id])
    try db.execute(sql: "DELETE FROM food_entries WHERE id = ?", arguments: [id])
  }

  /// Deletes a logged meal and its items.
  public func deleteEntry(id: String, now: Date = Date()) throws {
    try writer.write { db in try Self.deleteEntry(db, id: id) }
  }

  /// A meal time, rounded to the half hour by the caller; it must fall in
  /// the meal's food day. nil: no time.
  static func setEatenAt(_ db: Database, id: String, eatenAt: String?, now: Date) throws {
    guard let day = try String.fetchOne(db, sql: "SELECT day FROM food_entries WHERE id = ?", arguments: [id]) else {
      throw InputError(description: "That meal no longer exists")
    }
    if let eatenAt, !FoodDay.inMealDay(day, eatenAt) {
      throw InputError(description: "That time isn't in the meal's day")
    }
    try db.execute(
      sql: "UPDATE food_entries SET eaten_at = ?, updated_at = ? WHERE id = ?", arguments: [eatenAt, Stored.iso(now), id])
  }

  /// Corrects a meal time (Food's row).
  public func setEatenAt(id: String, eatenAt: String?, now: Date = Date()) throws {
    try writer.write { db in try Self.setEatenAt(db, id: id, eatenAt: eatenAt, now: now) }
  }
}
