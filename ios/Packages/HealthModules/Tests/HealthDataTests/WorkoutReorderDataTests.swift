// A workout's Reorder (2026-11-12): the workout keeps its new order (its
// own list and its sets' positions), and "Change template" moves the
// template's rows, freezing the workouts that follow it first. The fixture
// is TrainTests' gym() (Full Body: Bench, Row; s1–s3 follow it).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func positions(_ database: LocalDatabase) throws -> [String] {
  try read(database) {
    try Row.fetchAll($0, sql: "SELECT id, position FROM template_exercises WHERE template_id = 't1' ORDER BY position")
      .map { "\($0["id"] as String)@\($0["position"] as Int)" }
  }
}
private func screen(_ database: LocalDatabase, _ id: String) throws -> SessionScreen {
  try #require(try read(database) { try Readouts.session($0, id: id, now: now) })
}
private func ownList(_ database: LocalDatabase, _ id: String) throws -> String? {
  try read(database) { try String.fetchOne($0, sql: "SELECT exercise_ids FROM workout_sessions WHERE id = ?", arguments: [id]) }
}

@Suite struct WorkoutReorderDataTests {
  @Test func theWorkoutKeepsItsNewOrder() throws {
    let database = try gym()
    let before = try screen(database, "s3")
    #expect(before.exerciseIds == ["bench", "row"])
    #expect(before.templateName == "Full Body")
    let ids = SessionSets.moved(before.exerciseIds, from: [1], to: 0)
    var rows = Dictionary(uniqueKeysWithValues: before.library.map { ($0.id, $0.initialRows()) })
    rows["row"] = [SetRow(reps: "10", weight: "40")]
    try database.setSessionExercises(sessionId: "s3", exerciseIds: ids, now: now)
    try database.saveSessionSets(sessionId: "s3", sets: SessionSets.toSetInputs(ids, rows), now: now)
    let after = try screen(database, "s3")
    #expect(after.exerciseIds == ["row", "bench"])
    // The sets follow: Row's set first, Bench's after it.
    let positions = try read(database) {
      try Row.fetchAll($0, sql: "SELECT exercise_id, position FROM sets WHERE session_id = 's3' ORDER BY position")
        .map { "\($0["exercise_id"] as String)@\($0["position"] as Int)" }
    }
    #expect(positions == ["row@0", "bench@1"])
    // The template is untouched until asked.
    #expect(after.templateIds == ["bench", "row"])
    #expect(SessionSets.templateOrder(workout: after.exerciseIds, template: after.templateIds) == ["row", "bench"])
  }

  @Test func changeTemplateMovesItsRows() throws {
    let database = try gym()
    try database.setSessionExercises(sessionId: "s3", exerciseIds: ["row", "bench"], now: now)
    try database.setTemplateOrder(templateId: "t1", exerciseIds: ["row", "bench"], now: now)
    #expect(try read(database) { try Readouts.template($0, id: "t1") }?.items.map(\.exercise.id) == ["row", "bench"])
    // The older workouts that followed the template keep the order they had.
    #expect(try ownList(database, "s1") == #"["bench","row"]"#)
    #expect(try ownList(database, "s2") == #"["bench","row"]"#)
    #expect(try screen(database, "s3").exerciseIds == ["row", "bench"])
    #expect(try positions(database) == ["te2@0", "te1@1"])
    // Back again.
    try database.setTemplateOrder(templateId: "t1", exerciseIds: ["bench", "row"], now: now)
    #expect(try positions(database) == ["te1@0", "te2@1"])
    #expect(try read(database) { try Readouts.template($0, id: "t1") }?.items.map(\.exercise.id) == ["bench", "row"])
  }

  @Test func exercisesNotNamedKeepTheirOrderAfterTheNamedOnes() throws {
    let database = try gym()
    try database.addToTemplate("t1", exerciseId: "curl", now: now)
    try database.setTemplateOrder(templateId: "t1", exerciseIds: ["curl", "nope"], now: now)
    #expect(try read(database) { try Readouts.template($0, id: "t1") }?.items.map(\.exercise.id) == ["curl", "bench", "row"])
  }
}
