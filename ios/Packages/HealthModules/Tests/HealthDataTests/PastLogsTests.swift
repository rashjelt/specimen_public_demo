// Batch E1: an edit asks about past logs only when it changes them, and
// "Only new logs" (fixPast false) leaves them as logged.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)
private let user = "00000000-0000-0000-0000-000000000001"

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }

/// Oats with one logged breakfast, Rice never logged, an espresso with one
/// logged cup.
private func pantry() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    try insert(
      db, "foods",
      json: """
        [{"id":"oats","user_id":"\(user)","name":"Oats","kcal_100g":370,"protein_100g":13,"carbs_100g":60,"fat_100g":7,
          "fiber_100g":10,"default_grams":60,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
          "micros":[{"key":"iron","name":"Iron","unit":"mg","amount":4.2}],"substance":null,"abv":null,"serving":null,
          "kcal_auto":false},
         {"id":"rice","user_id":"\(user)","name":"Rice","kcal_100g":350,"protein_100g":7,"carbs_100g":78,"fat_100g":1,
          "fiber_100g":null,"default_grams":70,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
          "micros":[],"substance":null,"abv":null,"serving":null,"kcal_auto":false}]
        """)
    try insert(
      db, "food_entries",
      json: """
        [{"id":"e1","user_id":"\(user)","day":"2026-11-07","name":"Breakfast","meal_id":null,
          "eaten_at":"2026-11-07T06:00:00+00:00","created_at":"2026-11-07T06:05:00+00:00","routine":null}]
        """)
    try insert(
      db, "food_entry_items",
      json: """
        [{"id":"i1","user_id":"\(user)","entry_id":"e1","food_id":"oats","position":0,"name":"Oats","grams":80,"kcal_100g":370,
          "protein_100g":13,"carbs_100g":60,"fat_100g":7,"fiber_100g":10,"unit":"g",
          "micros_100":[{"key":"iron","name":"Iron","unit":"mg","amount":4.2}],"abv":null,"substance":null,"serving":null}]
        """)
    try insert(
      db, "intake_products",
      json: """
        [{"id":"esp","user_id":"\(user)","substance":"caffeine","name":"Espresso","unit":"cup","default_dose":1,
          "content":[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":80}],"strength":80,"strength_unit":"mg",
          "archived":false,"position":0,"created_at":"2026-10-01T00:00:00+00:00","deleted_at":null}]
        """)
    try insert(
      db, "intake_entries",
      json: """
        [{"id":"c1","user_id":"\(user)","substance":"caffeine","product_id":"esp","name":"Espresso","unit":"cup","dose":1,
          "content":[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":80}],"strength":80,"strength_unit":"mg",
          "taken_at":"2026-11-07T07:00:00+00:00","created_at":"2026-11-07T07:00:00+00:00","routine":null}]
        """)
  }
  return database
}

private func oats(name: String = "Oats", kcal: Double = 370) -> FoodLabel {
  FoodLabel(
    name: name, per100: Per100(kcal: kcal, protein: 13, carbs: 60, fat: 7, fiber: 10), defaultGrams: 60,
    micros: [Micro(key: "iron", name: "Iron", unit: "mg", amount: 4.2)])
}

private func espresso(name: String = "Espresso", strength: Double = 80) -> IntakeProductInput {
  IntakeProductInput(id: "esp", substance: "caffeine", name: name, unit: "cup", defaultDose: 1, strength: strength, strengthUnit: "mg")
}

@Suite struct PastLogsTests {
  @Test func asksOnlyWhenAnEditChangesWhatPastLogsSay() throws {
    let database = try pantry()
    #expect(try database.editChangesPastLogs(foodId: "oats", label: oats(name: "Rolled oats")) == false)
    #expect(try database.editChangesPastLogs(foodId: "oats", label: oats(kcal: 380)) == true)
    var label = oats()
    label.micros = []
    #expect(try database.editChangesPastLogs(foodId: "oats", label: label) == true)
    // Never logged, or new: nothing to ask about.
    #expect(
      try database.editChangesPastLogs(
        foodId: "rice", label: FoodLabel(name: "Rice", per100: Per100(kcal: 360, protein: 7, carbs: 78, fat: 1, fiber: nil)))
        == false)
    #expect(try database.editChangesPastLogs(foodId: "new", label: oats()) == false)

    #expect(try database.editChangesPastLogs(espresso(name: "Double espresso")) == false)
    #expect(try database.editChangesPastLogs(espresso(strength: 120)) == true)
  }

  @Test func onlyNewLogsKeepsALoggedLabelAlsoWhenItsAmountIsEdited() throws {
    let database = try pantry()
    try database.updateFood(id: "oats", label: oats(name: "Oats (new recipe)", kcal: 390), fixPast: false, now: now)
    let logged = { try read(database) { try Row.fetchOne($0, sql: "SELECT name, kcal_100g, grams FROM food_entry_items") } }
    #expect(try logged()?["name"] == "Oats")
    #expect(try logged()?["kcal_100g"] == 370.0)

    try database.updateEntry(id: "e1", name: "Breakfast", items: [MealItemInput(id: "i1", foodId: "oats", grams: 90)], now: now)
    #expect(try logged()?["kcal_100g"] == 370.0)
    #expect(try logged()?["grams"] == 90.0)

    // A new log takes the new label.
    try database.logEntry(day: "2026-11-07", name: "Snack", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 40)], now: now)
    #expect(
      try read(database) { try Double.fetchOne($0, sql: "SELECT kcal_100g FROM food_entry_items WHERE grams = 40") } == 390)
  }

  /// Audit step A, finding 7 (decisions.md 2026-12-06 "Audit fixes, wrong
  /// numbers step A"): the meal editor shows the label Save keeps.
  @Test func theEditorShowsTheLabelSaveKeeps() throws {
    let database = try pantry()
    try database.updateFood(id: "oats", label: oats(kcal: 200), now: now)
    try database.updateEntry(id: "e1", name: "Breakfast", items: [MealItemInput(id: "i1", foodId: "oats", grams: 150)], now: now)
    func editorKcal() throws -> (oats: Double?, rice: Double?) {
      let home = try read(database) { try Readouts.foodHome($0, now: now) }
      let entry = try #require(home.entries.first { $0.id == "e1" })
      let kcal = { (id: String, grams: Double) in
        entry.editLabel(foodId: id, food: home.food(id)).map { Nutrition.itemMacros($0.per100, grams: grams).kcal }
      }
      return (kcal("oats", 150), kcal("rice", 100))
    }
    try database.updateFood(id: "oats", label: oats(kcal: 250), fixPast: false, now: now)
    #expect(try editorKcal().oats == 300)  // 150 × 200 / 100, not 150 × 250 / 100 = 375
    #expect(try editorKcal().rice == 350)  // not in the meal: the food's own label
    try database.updateFood(id: "oats", label: oats(kcal: 250), fixPast: true, now: now)
    #expect(try editorKcal().oats == 375)
  }

  @Test func changePastLogsTooIsTheDefault() throws {
    let database = try pantry()
    try database.updateFood(id: "oats", label: oats(kcal: 380), now: now)
    #expect(try read(database) { try Double.fetchOne($0, sql: "SELECT kcal_100g FROM food_entry_items") } == 380)
  }

  @Test func onlyNewLogsKeepsALoggedProductsStrength() throws {
    let database = try pantry()
    try database.saveIntakeProduct(espresso(strength: 120), fixPast: false, now: now)
    #expect(try read(database) { try Double.fetchOne($0, sql: "SELECT strength FROM intake_entries") } == 80)
    try database.saveIntakeProduct(espresso(strength: 100), now: now)
    #expect(try read(database) { try Double.fetchOne($0, sql: "SELECT strength FROM intake_entries") } == 100)
  }
}
