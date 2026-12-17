// One action, one transaction (docs/audit-save-failures-plan.md step 2):
// each action saves whole, and when its last table fails (a RAISE(ABORT)
// trigger, as DayMarkDataTests does) nothing of it is saved. Food on
// FoodTests' `kitchen()`, Gym on TrainTests' `gym()`; supplements:
// SupplementSaveTests.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let user = "00000000-0000-0000-0000-000000000001"

private func count(_ d: LocalDatabase, _ sql: String) throws -> Int { try d.writer.read { try Int.fetchOne($0, sql: sql) ?? 0 } }
private func text(_ d: LocalDatabase, _ sql: String) throws -> String? { try d.writer.read { try String.fetchOne($0, sql: sql) } }

/// The next save fails at this table (`when`: the trigger's condition).
func failing(_ d: LocalDatabase, _ timing: String, _ table: String, when: String = "1") throws {
  try d.writer.write {
    try $0.execute(
      sql: "CREATE TRIGGER fail_\(table) BEFORE \(timing) ON \(table) WHEN \(when) BEGIN SELECT RAISE(ABORT, 'disk full'); END")
  }
}

private let suggested = SuggestionRecord(
  day: "2026-11-07", accepted: true, mealId: "m1", entryId: nil, name: "Porridge", items: [.init(foodId: "oats", grams: 60)],
  kcal: 222, protein: 7.8, kcalLeft: 500, proteinLeft: nil, estimate: nil)

@Suite struct FoodJointWriteTests {
  @Test func saveAsMealWhoseLogFailsSavesNoMeal() throws {
    let d = try kitchen()
    try failing(d, "INSERT", "food_entries")
    #expect(throws: (any Error).self) {
      try d.logEntry(
        day: "2026-11-07", name: "Big oats", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 120)], saveAsMeal: true,
        now: now)
    }
    #expect(try count(d, "SELECT COUNT(*) FROM meals") == 1)
    #expect(try count(d, "SELECT COUNT(*) FROM meal_items") == 1)
  }

  @Test func anAcceptedSuggestionIsKeptWithItsLog() throws {
    let d = try kitchen()
    let id = try d.logSuggestedMeal(
      day: "2026-11-07", name: "Porridge", mealId: "m1", items: [MealItemInput(foodId: "oats", grams: 60)], chosenTime: nil,
      suggestion: suggested, now: now)
    #expect(try text(d, "SELECT entry_id FROM meal_suggestions WHERE status = 'accepted'") == id)
    #expect(try count(d, "SELECT COUNT(*) FROM food_entry_items WHERE entry_id = '\(id)'") == 1)
  }

  /// Before, the log stayed and a retry logged the meal twice.
  @Test func aSuggestionThatFailsLogsNothing() throws {
    let d = try kitchen()
    try failing(d, "INSERT", "meal_suggestions")
    #expect(throws: (any Error).self) {
      try d.logSuggestedMeal(
        day: "2026-11-07", name: "Porridge", mealId: "m1", items: [MealItemInput(foodId: "oats", grams: 60)], chosenTime: nil,
        suggestion: suggested, now: now)
    }
    #expect(try count(d, "SELECT COUNT(*) FROM food_entries") == 2)
    #expect(try count(d, "SELECT COUNT(*) FROM food_entry_items") == 2)
  }

  @Test func aMealEditSavesItsTimeWithIt() throws {
    let d = try kitchen()
    try d.editEntry(
      id: "e1", name: "Brunch", items: [MealItemInput(id: "i1", foodId: "oats", grams: 90)], eatenAt: "2026-11-07T08:00:00.000Z",
      now: now)
    #expect(try text(d, "SELECT name || ' ' || eaten_at FROM food_entries WHERE id = 'e1'") == "Brunch 2026-11-07T08:00:00.000Z")
    #expect(try count(d, "SELECT grams FROM food_entry_items WHERE id = 'i1'") == 90)
  }

  /// Reachable without a trigger: a time outside the meal's day.
  @Test func aTimeOutsideItsDayLeavesTheNameAndItemsAsTheyWere() throws {
    let d = try kitchen()
    #expect(throws: InputError.self) {
      try d.editEntry(
        id: "e1", name: "Brunch", items: [MealItemInput(id: "i1", foodId: "oats", grams: 90)], eatenAt: "2026-11-09T10:00:00.000Z",
        now: now)
    }
    #expect(try text(d, "SELECT name || ' ' || eaten_at FROM food_entries WHERE id = 'e1'") == "Breakfast 2026-11-07T06:00:00+00:00")
    #expect(try count(d, "SELECT grams FROM food_entry_items WHERE id = 'i1'") == 80)
  }
}

private let fly = NewExercise(
  id: "fly", name: "Cable Fly", muscleGroup: "Chest", secondaryMuscles: nil, equipment: "Cable", incrementKg: 2.5)

private func templateRows(_ d: LocalDatabase, _ template: String = "t1") throws -> [String] {
  try d.writer.read {
    try String.fetchAll(
      $0, sql: "SELECT exercise_id || ' ' || target_sets || 'x' || rep_low || '-' || rep_high FROM template_exercises WHERE template_id = ? ORDER BY position",
      arguments: [template])
  }
}

@Suite struct TemplateJointWriteTests {
  @Test func aNewExerciseOnATemplateWithItsNumbers() throws {
    let d = try gym()
    try d.addExerciseToTemplate(templateId: "t1", exercise: fly, numbers: TemplateNumbers(targetSets: 4, repLow: 10, repHigh: 15), now: now)
    #expect(try templateRows(d) == ["bench 2x8-10", "row 3x8-12", "fly 4x10-15"])
  }

  @Test func aNewExerciseWhoseRowFailsIsntMade() throws {
    let d = try gym()
    try failing(d, "INSERT", "template_exercises")
    #expect(throws: (any Error).self) {
      try d.addExerciseToTemplate(templateId: "t1", exercise: fly, numbers: .standard, now: now)
    }
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'fly'") == 0)
    #expect(try templateRows(d) == ["bench 2x8-10", "row 3x8-12"])
  }

  @Test func aDuplicateThatFailsLeavesNoCopy() throws {
    let d = try gym()
    try failing(d, "INSERT", "template_exercises", when: "NEW.exercise_id = 'row'")
    #expect(throws: (any Error).self) { try d.duplicateTemplate(id: "t1", name: "Copy", now: now) }
    #expect(try count(d, "SELECT COUNT(*) FROM workout_templates") == 1)
    #expect(try count(d, "SELECT COUNT(*) FROM template_exercises") == 2)
  }

  @Test func aWorkoutSavedAsTemplateThatFailsLeavesNoTemplate() throws {
    let d = try gym()
    let id = try d.startSession(templateId: nil, now: now)
    try d.saveSessionSets(
      sessionId: id,
      sets: [SetInput(id: "x1", exercise_id: "row", position: 0, reps: 10, weight_kg: 50, is_warmup: false, rir: 2, done_at: nil)],
      now: now)
    try failing(d, "UPDATE", "workout_sessions", when: "NEW.template_id IS NOT NULL")
    #expect(throws: (any Error).self) { try d.saveWorkoutAsTemplate(sessionId: id, name: "Pull", now: now) }
    #expect(try count(d, "SELECT COUNT(*) FROM workout_templates") == 1)
    #expect(try count(d, "SELECT COUNT(*) FROM template_exercises") == 2)
  }
}

private func flySet(_ position: Int) -> SetInput {
  SetInput(id: "f1", exercise_id: "fly", position: position, reps: 12, weight_kg: 15, is_warmup: false, rir: 2, done_at: nil)
}
private let c1 = SetInput(
  id: "c1", exercise_id: "bench", position: 0, reps: 8, weight_kg: 65, is_warmup: false, rir: 2, done_at: "2026-11-07T16:05:00+00:00")

@Suite struct WorkoutChangeTests {
  @Test func aMadeExerciseWithTheListSetsAndTemplate() throws {
    let d = try gym()
    try d.changeSessionExercises(
      sessionId: "s3", exerciseIds: ["bench", "row", "fly"], sets: [c1, flySet(1)], made: fly,
      template: TemplateChange(templateId: "t1", from: nil, to: "fly"), now: now)
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'fly'") == 1)
    #expect(try text(d, "SELECT exercise_ids FROM workout_sessions WHERE id = 's3'") == #"["bench","row","fly"]"#)
    #expect(try count(d, "SELECT COUNT(*) FROM sets WHERE session_id = 's3'") == 2)
    #expect(try templateRows(d) == ["bench 2x8-10", "row 3x8-12", "fly 3x8-12"])
  }

  @Test func aTemplateChangeThatFailsSavesNoneOfIt() throws {
    let d = try gym()
    try failing(d, "INSERT", "template_exercises")
    #expect(throws: (any Error).self) {
      try d.changeSessionExercises(
        sessionId: "s3", exerciseIds: ["bench", "row", "fly"], sets: [c1, flySet(1)], made: fly,
        template: TemplateChange(templateId: "t1", from: nil, to: "fly"), now: now)
    }
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'fly'") == 0)
    #expect(try text(d, "SELECT exercise_ids FROM workout_sessions WHERE id = 's3'") == nil)
    #expect(try count(d, "SELECT COUNT(*) FROM sets WHERE session_id = 's3'") == 1)
  }
}

/// Two nights out, 5 and 6 November.
private func twoNights() throws -> LocalDatabase {
  let d = try memoryDatabase()
  try d.writer.write { db in
    try insert(
      db, "nights",
      json: """
        [{"id":"n1","user_id":"\(user)","day":"2026-11-05","started_at":"2026-11-05T20:00:00+00:00","no_sleep":false,
          "created_at":"2026-11-05T20:00:00+00:00"},
         {"id":"n2","user_id":"\(user)","day":"2026-11-06","started_at":"2026-11-06T20:00:00+00:00","no_sleep":false,
          "created_at":"2026-11-06T20:00:00+00:00"}]
        """)
  }
  return d
}

@Suite struct NightsAndSettingsJointWriteTests {
  @Test func severalNightsGoTogether() throws {
    let d = try twoNights()
    try d.deleteNights(ids: ["n1", "n2"], now: now)
    #expect(try count(d, "SELECT COUNT(*) FROM nights") == 0)
  }

  @Test func severalNightsWhoseLastFailsAllStay() throws {
    let d = try twoNights()
    try failing(d, "DELETE", "nights", when: "OLD.id = 'n2'")
    #expect(throws: (any Error).self) { try d.deleteNights(ids: ["n1", "n2"], now: now) }
    #expect(try count(d, "SELECT COUNT(*) FROM nights") == 2)
  }

  @Test func restoreDefaultsKeepsOneHistoryRow() throws {
    let d = try memoryDatabase()
    try d.saveShowRir(true, now: now)
    try d.saveAccentColor("#123456", now: now)
    let before = try count(d, "SELECT COUNT(*) FROM profile_history")
    try d.restoreDefaultSettings(now: now)
    #expect(try count(d, "SELECT COUNT(*) FROM profile_history") == before + 1)
  }

  @Test func restoreDefaultsThatFailsChangesNothing() throws {
    let d = try memoryDatabase()
    try d.saveShowRir(true, now: now)
    try d.saveAccentColor("#123456", now: now)
    try failing(d, "UPDATE", "profile", when: "NEW.accent_color IS NULL")
    #expect(throws: (any Error).self) { try d.restoreDefaultSettings(now: now) }
    #expect(try count(d, "SELECT show_rir FROM profile") == 1)
  }
}
