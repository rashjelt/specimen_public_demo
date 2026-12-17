// Whether an edit to a food or an intake product would change what its past
// logs say (batch E1). The edit forms ask "Change past logs of this entry
// too?" only then: not for a new item, an item with no logs, or a change
// past logs don't copy (the name, the kind, the default amount).

import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// An ingredient, drink or caffeine food: true when it has logs and the
  /// edit changes a value they were logged with (unit, calories, macros,
  /// fiber, nutrients, ABV).
  public func editChangesPastLogs(foodId: String, label: FoodLabel) throws -> Bool {
    try writer.read { db in
      guard let old = try Row.fetchOne(db, sql: "SELECT * FROM foods WHERE id = ?", arguments: [foodId]),
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM food_entry_items WHERE food_id = ?)", arguments: [foodId])
          == true
      else { return false }
      return old["unit"] as String? != label.unit || old["kcal_100g"] as Double? != label.kcal_100g
        || old["protein_100g"] as Double? != label.protein_100g || old["carbs_100g"] as Double? != label.carbs_100g
        || old["fat_100g"] as Double? != label.fat_100g || old["fiber_100g"] as Double? != label.fiber_100g
        || old["abv"] as Double? != label.abv || Self.micros(old["micros"]) != label.micros
    }
  }

  /// The drinks and caffeine foods form's input (fiber isn't on it: kept).
  public func editChangesPastLogs(_ input: SubstanceFoodInput) throws -> Bool {
    let fiber = try writer.read { db in
      try Double.fetchOne(db, sql: "SELECT fiber_100g FROM foods WHERE id = ?", arguments: [input.id])
    }
    return try editChangesPastLogs(foodId: input.id, label: input.label(fiber: fiber))
  }

  /// A calorie-free item (supplement, caffeine pill, nicotine): true when
  /// it has logs and the edit changes their unit, strength or contents.
  public func editChangesPastLogs(_ input: IntakeProductInput) throws -> Bool {
    let unit = input.substance == "supplement" ? Intake.doseUnit : input.unit.trimmingCharacters(in: .whitespacesAndNewlines)
    let strength = input.strength_unit == nil ? nil : input.strength
    let strengthUnit = strength == nil ? nil : input.strength_unit
    let content = IntakeProductInput(
      id: input.id, substance: input.substance, name: input.name, unit: unit, defaultDose: input.default_dose,
      strength: strength, strengthUnit: strengthUnit, label: input.label
    ).content
    return try writer.read { db in
      guard let old = try Row.fetchOne(db, sql: "SELECT * FROM intake_products WHERE id = ?", arguments: [input.id]),
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM intake_entries WHERE product_id = ?)", arguments: [input.id])
          == true
      else { return false }
      return old["unit"] as String? != unit || old["strength"] as Double? != strength
        || old["strength_unit"] as String? != strengthUnit || Self.micros(old["content"]) != content
    }
  }

  /// A stored nutrient list; unreadable counts as changed.
  static func micros(_ json: String?) -> [Micro]? {
    guard let json else { return [] }
    return try? JSONDecoder().decode([Micro].self, from: Data(json.utf8))
  }
}
