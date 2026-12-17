// A supplement or ingredient saved with its switches, list and How often in
// one transaction (docs/audit-save-failures-plan.md step 2, finding 2), and
// a Both placement's two lists together. On SupplementTests' `cabinet()`:
// vitamin D on AM, magnesium on no list, fish oil (a food).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let morning = Date(timeIntervalSince1970: 1_794_038_400)  // 2026-11-07 10:00 in Helsinki
private let user = "00000000-0000-0000-0000-000000000001"

private func list(_ d: LocalDatabase, _ routine: String) throws -> [String] {
  try d.writer.read {
    try String.fetchAll(
      $0, sql: "SELECT COALESCE(product_id, food_id) FROM intake_routine_items WHERE routine = ? ORDER BY position", arguments: [routine])
  }
}
private func row(_ d: LocalDatabase, _ sql: String) throws -> Row? { try d.writer.read { try Row.fetchOne($0, sql: sql) } }

private func magnesium(_ name: String = "Magnesium") -> IntakeProductInput {
  IntakeProductInput(id: "mg", substance: "supplement", name: name, unit: Intake.doseUnit, defaultDose: 1, strength: nil, strengthUnit: nil)
}
private let sleepy = SupplementSwitchesInput(affectsSleepHours: 6, halfLifeHours: nil, positive: false, inInsights: false)
private func onPM(every: Double?) -> SupplementLists { SupplementLists(placement: .pm, everyDays: every, startDay: "2026-11-07") }

@Suite struct SupplementSaveTests {
  @Test func bothWhosePMListFailsLeavesAMAsItWas() throws {
    let d = try cabinet()
    try failing(d, "INSERT", "intake_routine_items", when: "NEW.routine = 'pm'")
    #expect(throws: (any Error).self) { try d.placeSupplement(.product("mg"), .both, now: morning) }
    #expect(try list(d, "am") == ["vitd"])
  }

  @Test func theItemItsSwitchesListAndHowOftenTogether() throws {
    let d = try cabinet()
    try d.saveSupplement(magnesium("Magnesium citrate"), switches: sleepy, lists: onPM(every: 3.5), now: morning)
    let p = try #require(try row(d, "SELECT * FROM intake_products WHERE id = 'mg'"))
    #expect(p["name"] as String == "Magnesium citrate" && p["affects_sleep_hours"] as Double? == 6 && !(p["in_insights"] as Bool))
    #expect(try list(d, "pm") == ["mg"])
    #expect(try row(d, "SELECT every_days, start_day FROM intake_routine_schedules WHERE product_id = 'mg'").map {
      "\($0["every_days"] as Double) \($0["start_day"] as String)"
    } == "3.5 2026-11-07")
  }

  @Test func aScheduleThatFailsLeavesTheItemSwitchesAndListAsTheyWere() throws {
    let d = try cabinet()
    try failing(d, "INSERT", "intake_routine_schedules")
    #expect(throws: (any Error).self) {
      try d.saveSupplement(magnesium("Magnesium citrate"), switches: sleepy, lists: onPM(every: 3.5), now: morning)
    }
    let p = try #require(try row(d, "SELECT * FROM intake_products WHERE id = 'mg'"))
    #expect(p["name"] as String == "Magnesium" && p["affects_sleep_hours"] as Double? == nil && p["in_insights"] as Bool)
    #expect(try list(d, "pm").isEmpty)
  }

  @Test func aFoodSupplementWhoseScheduleFailsIsntPlaced() throws {
    let d = try cabinet()
    try failing(d, "INSERT", "intake_routine_schedules")
    let krill = SubstanceFoodInput(
      id: "fish", substance: "supplement", name: "Krill oil", serving: 1, abv: nil, kcal100: 900, kcalAuto: false, protein100: 0,
      carbs100: 0, fat100: 100, micros: [])
    #expect(throws: (any Error).self) {
      try d.saveSupplement(krill, switches: nil, lists: SupplementLists(placement: .am, everyDays: 2, startDay: "2026-11-07"), now: morning)
    }
    #expect(try row(d, "SELECT name FROM foods WHERE id = 'fish'")?["name"] as String? == "Fish oil")
    #expect(try list(d, "am") == ["vitd"])
  }

  /// Saved unchanged, its schedule isn't rewritten: the days still count
  /// from its first start.
  @Test func savedUnchangedItKeepsItsSchedulesStartDay() throws {
    let d = try cabinet()
    try d.setRoutineSchedule(.product("vitd"), everyDays: 3.5, startDay: "2026-11-01", now: morning)
    let vitd = IntakeProductInput(
      id: "vitd", substance: "supplement", name: "Vitamin D", unit: Intake.doseUnit, defaultDose: 1, strength: 25, strengthUnit: "µg")
    try d.saveSupplement(
      vitd, switches: nil, lists: SupplementLists(placement: .am, everyDays: 3.5, startDay: "2026-11-07"), now: morning)
    #expect(try row(d, "SELECT start_day FROM intake_routine_schedules")?["start_day"] as String? == "2026-11-01")
  }

  @Test func everyXDaysNotANumberIsntReady() {
    #expect(!SupplementLists(placement: .am, everyDays: .nan, startDay: "2026-11-07").ready)
    #expect(SupplementLists(placement: .asNeeded, everyDays: .nan, startDay: "2026-11-07").ready)
    #expect(SupplementLists(placement: .pm, everyDays: nil, startDay: "2026-11-07").ready)
  }

  @Test func anIngredientWhoseSwitchesFailKeepsItsLabel() throws {
    let d = try cabinet()
    try failing(d, "UPDATE", "foods", when: "NEW.in_insights = 0")
    let label = FoodLabel(
      name: "Krill oil", per100: Per100(kcal: 900, protein: 0, carbs: 0, fat: 100, fiber: nil), defaultGrams: 1,
      substance: "supplement", serving: 1)
    #expect(throws: (any Error).self) { try d.saveIngredient(id: "fish", label: label, switches: sleepy, now: morning) }
    #expect(try row(d, "SELECT name FROM foods WHERE id = 'fish'")?["name"] as String? == "Fish oil")
  }

  @Test func aNewIngredientWithItsSwitches() throws {
    let d = try cabinet()
    let label = FoodLabel(
      name: "Gummy", per100: Per100(kcal: 300, protein: 0, carbs: 75, fat: 0, fiber: nil), defaultGrams: 3, substance: "supplement",
      serving: 3)
    let id = try d.saveIngredient(id: nil, label: label, switches: sleepy, now: morning)
    let f = try #require(try row(d, "SELECT * FROM foods WHERE id = '\(id)'"))
    #expect(f["name"] as String == "Gummy" && f["affects_sleep_hours"] as Double? == 6)
    // A new supplement goes on No list (save_food).
    #expect(try list(d, "none") == [id])
  }
}
