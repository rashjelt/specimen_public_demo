// Food's writes: ingredients, saved meals, goals and food day marks (logs:
// FoodLogWrites.swift), saved on the phone at once with what the server's
// functions did (log_food_entry, update_food_entry, save_meal, save_food): label
// snapshots, kept servings, default amounts, No list placement. Food's
// label history (keep_version) and the archive stamp (stamp_deleted_at)
// are the database's triggers (MirrorRules).
import Foundation
import GRDB
import HealthCore

/// One food in a meal or a log. `id` is the phone's id for the child row.
public struct MealItemInput: Codable, Equatable, Sendable {
  public let id: String
  public let food_id: String
  public let grams: Double

  public init(id: String = UUID().uuidString.lowercased(), foodId: String, grams: Double) {
    self.id = id
    food_id = foodId
    self.grams = grams
  }
}

/// An ingredient's label as saved.
public struct FoodLabel: Codable, Equatable, Sendable {
  public var name: String
  public var unit: String
  public var kcal_100g: Double
  public var protein_100g: Double
  public var carbs_100g: Double
  public var fat_100g: Double
  public var fiber_100g: Double?
  public var default_grams: Double?
  public var micros: [Micro]
  public var substance: String?
  public var abv: Double?
  public var serving: Double?
  public var kcal_auto: Bool
  /// A mix's ingredients and grams as confirmed (Food plan step 2c); nil
  /// for any other food, so a mix turned back into a single food loses
  /// its recipe.
  public var recipe: [RecipeItem]?
  /// The product's barcode as scanned and "openfoodfacts" on a food made
  /// from a fetch (Food plan step 3).
  public var barcode: String?
  public var catalog_source: String?
  /// The brand (2026-11-16).
  public var brand: String?

  public init(
    name: String, unit: String = "g", per100: Per100, defaultGrams: Double? = nil, micros: [Micro] = [],
    substance: String? = nil, abv: Double? = nil, serving: Double? = nil, kcalAuto: Bool = false, recipe: [RecipeItem]? = nil,
    barcode: String? = nil, catalogSource: String? = nil, brand: String? = nil
  ) {
    self.name = name
    self.brand = brand
    self.unit = unit
    kcal_100g = per100.kcal
    protein_100g = per100.protein
    carbs_100g = per100.carbs
    fat_100g = per100.fat
    fiber_100g = per100.fiber
    default_grams = defaultGrams
    self.micros = micros
    self.substance = substance
    self.abv = abv
    self.serving = serving
    kcal_auto = kcalAuto
    self.recipe = recipe
    self.barcode = barcode
    catalog_source = catalogSource
  }

  /// The name and the brand, as the name builder takes them.
  public var names: FoodName { FoodName(name, brand: brand) }
}

public struct TargetsInput: Codable, Equatable, Sendable {
  public let daily_kcal: Int?
  public let daily_protein_g: Int?
  public let deficit_kcal: Int
  public init(dailyKcal: Int?, dailyProteinG: Int?, deficitKcal: Int) {
    daily_kcal = dailyKcal
    daily_protein_g = dailyProteinG
    deficit_kcal = deficitKcal
  }
}

/// The input checks for Food.
public enum FoodChecks {
  public static let substances = ["alcohol", "caffeine", "supplement"]

  static func text(_ s: String, _ max: Int, _ what: String) throws -> String {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty || t.count > max { throw InputError(description: "\(what): 1–\(max) characters") }
    return t
  }

  static func num(_ x: Double?, _ lo: Double, _ hi: Double, _ what: String) throws {
    if let x, !(x >= lo && x <= hi) { throw InputError(description: "\(what) must be between \(Format.metric(lo)) and \(Format.metric(hi))") }
  }

  /// The items as they are saved: each amount as typed
  /// (docs/audit-save-failures-plan.md step 3), checked.
  static func items(_ items: [MealItemInput]) throws -> [MealItemInput] {
    if items.count > 100 { throw InputError(description: "Too many items") }
    for i in items {
      try num(i.grams, 0, 100_000, "Amount")
      if i.grams == 0 || !i.grams.isFinite { throw InputError(description: "Amount needed") }
    }
    return items
  }

  public static func label(_ f: FoodLabel) throws -> FoodLabel {
    var f = f
    f.name = try text(f.name, 120, "Name")
    f.brand = try FoodNames.saved(f.brand).map { try text($0, 80, "Brand") }
    if !["g", "ml"].contains(f.unit) { throw InputError(description: "Bad unit") }
    try num(f.kcal_100g, 0, 10_000, "Calories")
    try num(f.protein_100g, 0, 1_000, "Protein")
    try num(f.carbs_100g, 0, 1_000, "Carbs")
    try num(f.fat_100g, 0, 1_000, "Fat")
    try num(f.fiber_100g, 0, 1_000, "Fiber")
    try num(f.default_grams, 0, 100_000, "Amount")
    try num(f.abv, 0, 100, "ABV")
    try num(f.serving, 0, 100_000, "Serving")
    if let s = f.substance, !substances.contains(s) { throw InputError(description: "Bad kind") }
    let supplement = f.substance == "supplement"
    if supplement, let e = LoggedInput.doseWeightError(f.serving) { throw InputError(description: e) }
    if f.default_grams == 0 || f.serving == 0 { throw InputError(description: "Amount needed") }
    if f.micros.count > 300 { throw InputError(description: "Too many nutrients") }
    for m in f.micros {
      _ = try text(m.key, 80, "Nutrient key")
      _ = try text(m.name, 120, "Nutrient name")
      if m.unit.count > 20 { throw InputError(description: "Bad nutrients") }
      if let source = m.source { _ = try text(source, 80, "Nutrient source") }
      try num(m.amount, 0, 1e6, "Nutrient amount")
    }
    // As the database's checks: digits as scanned, the one source.
    if let code = f.barcode, !OpenFoodFacts.isBarcode(code) { throw InputError(description: "Bad barcode") }
    if let s = f.catalog_source, s != OpenFoodFacts.catalogSource { throw InputError(description: "Bad source") }
    // A recipe is refused when wrong, never trimmed: its numbers are kept as entered.
    if let recipe = f.recipe {
      if recipe.count > 100 { throw InputError(description: "Too many ingredients") }
      for item in recipe {
        if item.code.isEmpty || item.code.count > 20 { throw InputError(description: "Bad ingredient") }
        try num(item.grams, 0, 1_000, "Ingredient amount")
      }
    }
    return f
  }

  public static func targets(_ t: TargetsInput) throws -> TargetsInput {
    if let k = t.daily_kcal, !(1...20_000).contains(k) { throw InputError(description: "Calories must be between 1 and 20 000") }
    if let p = t.daily_protein_g, !(1...1_000).contains(p) { throw InputError(description: "Protein must be between 1 and 1 000") }
    // Refused, never clamped: what was entered is saved as entered.
    if !(-FoodTargets.maxDeficit...FoodTargets.maxDeficit).contains(t.deficit_kcal) {
      throw InputError(description: "Deficit or surplus must be at most 1 000 kcal")
    }
    return t
  }
}

// MARK: - Local writes

extension LocalDatabase {
  // Logs, their edits and times: FoodLogWrites.swift.

  /// A new ingredient with the phone's id; a supplement
  /// goes on No list. Returns its id.
  @discardableResult
  public func createFood(_ label: FoodLabel, id: String = UUID().uuidString.lowercased(), now: Date = Date()) throws -> String {
    try saveFood(id: id, label: label, now: now)
    return id
  }

  /// An ingredient's label: logged items get the new
  /// label (amounts untouched), or with `fixPast` false keep the one they
  /// were logged with; turned into a supplement it goes on No list, turned
  /// back it leaves every list.
  public func updateFood(id: String, label: FoodLabel, fixPast: Bool = true, now: Date = Date()) throws {
    try saveFood(id: id, label: label, fixPast: fixPast, now: now)
  }

  /// save_food. `fromLibrary`: the substance library's save of a drink or
  /// caffeine food, which leaves the lists alone and keeps the food's
  /// recipe, barcode, catalog_source and brand.
  func saveFood(id: String, label: FoodLabel, fromLibrary: Bool = false, fixPast: Bool = true, now: Date) throws {
    let food = try FoodChecks.label(label)
    let userId = userId
    try writer.write { db in
      try Self.saveFood(db, userId: userId, id: id, food: food, fromLibrary: fromLibrary, fixPast: fixPast, now: now)
    }
  }

  /// saveFood's body on an open write; `food` already checked
  /// (`FoodChecks.label`).
  static func saveFood(_ db: Database, userId: String, id: String, food: FoodLabel, fromLibrary: Bool, fixPast: Bool, now: Date)
    throws
  {
    let routineItemId = UUID().uuidString.lowercased()
    let old = try Row.fetchOne(db, sql: "SELECT * FROM foods WHERE id = ?", arguments: [id])
    let was = (old?["substance"] as String?) == "supplement"
    let isNow = food.substance == "supplement"
    let stamp = Stored.iso(now)
    let micros = try Stored.json(food.micros)
    let recipe = try food.recipe.map { try Stored.json($0) }
    func kept(_ column: String) -> String { fromLibrary ? "foods.\(column)" : "excluded.\(column)" }
    try db.execute(
      sql: """
        INSERT INTO foods (id, user_id, name, kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, default_grams, archived,
          created_at, unit, micros, substance, abv, serving, kcal_auto, recipe, barcode, catalog_source, brand,
          deleted_at, updated_at, change_xid)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, 0)
        ON CONFLICT (id) DO UPDATE SET name = excluded.name, kcal_100g = excluded.kcal_100g,
          protein_100g = excluded.protein_100g, carbs_100g = excluded.carbs_100g, fat_100g = excluded.fat_100g,
          fiber_100g = excluded.fiber_100g, default_grams = excluded.default_grams, unit = excluded.unit,
          micros = excluded.micros, substance = excluded.substance, abv = excluded.abv, serving = excluded.serving,
          kcal_auto = excluded.kcal_auto, recipe = \(kept("recipe")), barcode = \(kept("barcode")),
          catalog_source = \(kept("catalog_source")), brand = \(kept("brand")),
          updated_at = excluded.updated_at
        """,
      arguments: [
        id, userId, food.name, food.kcal_100g, food.protein_100g, food.carbs_100g, food.fat_100g, food.fiber_100g,
        food.default_grams, stamp, food.unit, micros, food.substance, food.abv, food.serving, food.kcal_auto, recipe,
        food.barcode, food.catalog_source, food.brand, stamp,
      ])
    if old != nil && fixPast {
      // The name and brand as the food now has them (a drink's save keeps its own).
      try db.execute(
        sql: """
          UPDATE food_entry_items SET name = ?, unit = ?, kcal_100g = ?, protein_100g = ?, carbs_100g = ?, fat_100g = ?,
            fiber_100g = ?, micros_100 = ?, abv = ?, substance = ?, updated_at = ?,
            brand = (SELECT brand FROM foods WHERE id = ?)
          WHERE food_id = ?
          """,
        arguments: [
          food.name, food.unit, food.kcal_100g, food.protein_100g, food.carbs_100g, food.fat_100g, food.fiber_100g,
          micros, food.abv, food.substance, stamp, id, id,
        ])
    }
    guard !fromLibrary else { return }
    if isNow && !was {
      let onNone = try String.fetchOne(
        db, sql: "SELECT id FROM intake_routine_items WHERE routine = 'none' AND food_id = ?", arguments: [id])
      if onNone == nil {
        let next = try Int.fetchOne(
          db, sql: "SELECT COALESCE(MAX(position) + 1, 0) FROM intake_routine_items WHERE routine = 'none'") ?? 0
        try db.execute(
          sql: """
            INSERT INTO intake_routine_items (id, user_id, routine, product_id, food_id, position, created_at, updated_at, change_xid)
            VALUES (?, ?, 'none', NULL, ?, ?, ?, ?, 0)
            """, arguments: [routineItemId, userId, id, next, stamp, stamp])
      }
    } else if was && !isNow {
      try db.execute(sql: "DELETE FROM intake_routine_items WHERE food_id = ?", arguments: [id])
    }
  }

  /// Hides an ingredient from pickers or brings it back (the trigger
  /// stamps or clears its deleted_at).
  public func setFoodArchived(id: String, archived: Bool, now: Date = Date()) throws {
    try setArchived(table: "foods", id: id, archived: archived, now: now)
  }

  /// Hides a saved meal or brings it back.
  public func setMealArchived(id: String, archived: Bool, now: Date = Date()) throws {
    try setArchived(table: "meals", id: id, archived: archived, now: now)
  }

  func setArchived(table: String, id: String, archived: Bool, now: Date) throws {
    try writer.write { db in
      try db.execute(sql: "UPDATE \(table) SET archived = ? WHERE id = ?", arguments: [archived, id])
    }
  }

  /// A saved meal, new (the phone's id) or replaced.
  public func saveMeal(id: String, name: String, items: [MealItemInput], now: Date = Date()) throws {
    let cleanName = try FoodChecks.text(name, 200, "Name")
    let userId = userId
    try writer.write { db in
      try Self.writeMeal(db, userId: userId, id: id, name: cleanName, items: try FoodChecks.items(items), now: now)
    }
  }

  /// saveMeal's body, on an open write (a log's "Log & save as meal" too);
  /// `items` already as saved.
  static func writeMeal(_ db: Database, userId: String, id: String, name: String, items: [MealItemInput], now: Date) throws {
    let old = try String.fetchAll(db, sql: "SELECT id FROM meal_items WHERE meal_id = ?", arguments: [id])
    let stamp = Stored.iso(now)
    try db.execute(
      sql: """
        INSERT INTO meals (id, user_id, name, archived, created_at, updated_at, change_xid) VALUES (?, ?, ?, 0, ?, ?, 0)
        ON CONFLICT (id) DO UPDATE SET name = excluded.name, updated_at = excluded.updated_at
        """, arguments: [id, userId, name, stamp, stamp])
    let keep = Set(items.map(\.id))
    for o in old where !keep.contains(o) {
      try db.execute(sql: "DELETE FROM meal_items WHERE id = ?", arguments: [o])
    }
    for (i, item) in items.enumerated() {
      try db.execute(
        sql: """
          INSERT INTO meal_items (id, user_id, meal_id, food_id, position, grams, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT (id) DO UPDATE SET meal_id = excluded.meal_id, food_id = excluded.food_id,
            position = excluded.position, grams = excluded.grams, updated_at = excluded.updated_at
          """, arguments: [item.id, userId, id, item.food_id, i, item.grams, stamp])
    }
  }

  /// Food → Goals: a deficit or surplus over 1000 kcal
  /// is refused (negative = surplus), the old
  /// weekly override cleared. The history row is the trigger's.
  public func saveTargets(_ t: TargetsInput, now: Date = Date()) throws {
    let targets = try FoodChecks.targets(t)
    let userId = userId
    try writer.write { db in
      try db.execute(
        sql: """
          INSERT INTO nutrition_targets (user_id, daily_kcal, weekly_kcal, daily_protein_g, updated_at, deficit_kcal, change_xid)
          VALUES (?, ?, NULL, ?, ?, ?, 0)
          ON CONFLICT (user_id) DO UPDATE SET daily_kcal = excluded.daily_kcal, weekly_kcal = NULL,
            daily_protein_g = excluded.daily_protein_g, updated_at = excluded.updated_at, deficit_kcal = excluded.deficit_kcal
          """,
        arguments: [userId, targets.daily_kcal, targets.daily_protein_g, Stored.iso(now), targets.deficit_kcal])
    }
  }

  /// A 0–50 kcal food day's answer: fasted, not
  /// logged, or nil to clear it.
  public func setFoodDayMark(day: String, status: FoodDayMark?, now: Date = Date()) throws {
    let userId = userId
    try writer.write { db in
      if let status {
        try db.execute(
          sql: """
            INSERT INTO food_day_marks (user_id, day, status, updated_at, change_xid) VALUES (?, ?, ?, ?, 0)
            ON CONFLICT (user_id, day) DO UPDATE SET status = excluded.status, updated_at = excluded.updated_at
            """, arguments: [userId, day, status.rawValue, Stored.iso(now)])
      } else {
        try db.execute(sql: "DELETE FROM food_day_marks WHERE day = ?", arguments: [day])
      }
    }
  }
}
