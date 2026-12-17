// The exercise list (2026-11-12): an exercise's name and equipment, and a
// delete only while no set of it exists. The fixture is
// TrainTests' gym() (Full Body: Bench, Row; Curl with sets) plus Fly, on
// Full Body, without sets.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)
private let user = "00000000-0000-0000-0000-000000000001"

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }

private func withFly(downloaded: Bool = true) throws -> LocalDatabase {
  let database = try gym()
  try database.writer.write { db in
    try insert(
      db, "exercises",
      json: """
        [{"id":"fly","user_id":"\(user)","name":"Chest Fly (Cable)","muscle_group":"Chest","equipment":"Cable","is_dumbbell":false,
          "increment_kg":5,"created_at":"2026-10-01T00:00:00+00:00","rest_seconds":90,"note":null,"secondary_muscles":["Front delts"]}]
        """)
    try insert(
      db, "template_exercises",
      json: #"[{"id":"te9","user_id":"\#(user)","template_id":"t1","exercise_id":"fly","position":2,"target_sets":3,"rep_low":8,"rep_high":12}]"#)
    // The insert's trigger froze the workouts; Fly was on Full Body all along.
    try db.execute(sql: "UPDATE workout_sessions SET exercise_ids = NULL")
    if downloaded {
      try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('downloaded_at', '2026-11-07T00:00:00Z')")
    }
  }
  return database
}

@Suite struct ExerciseEditTests {
  @Test func renameAndReEquip() throws {
    let database = try withFly()
    try database.updateExercise(id: "fly", name: "  Chest Fly (Dumbbell) ", equipment: "Dumbbell", now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT name, equipment, is_dumbbell FROM exercises WHERE id = 'fly'") })
    #expect(row["name"] as String == "Chest Fly (Dumbbell)")
    #expect(row["equipment"] as String == "Dumbbell")
    #expect(row["is_dumbbell"] as Bool)
  }

  @Test func aNameAnotherExerciseHasIsRefused() throws {
    let database = try withFly()
    #expect(throws: InputError.self) { try database.updateExercise(id: "fly", name: "bench  press", equipment: "Cable", now: now) }
    #expect(throws: InputError.self) { try database.updateExercise(id: "fly", name: " ", equipment: "Cable", now: now) }
    #expect(throws: InputError.self) { try database.updateExercise(id: "fly", name: "Fly", equipment: "Trap bar", now: now) }
    // Its own name, other case: fine.
    try database.updateExercise(id: "fly", name: "chest fly (cable)", equipment: "Cable", now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT name FROM exercises WHERE id = 'fly'") } == "chest fly (cable)")
  }

  /// Step 3: the phone has everything, so no full download is waited for.
  @Test func deleteOnlyWithoutSets() throws {
    let database = try withFly(downloaded: false)
    #expect(throws: InputError.self) { try database.deleteExercise(id: "bench", now: now) }
    #expect(try read(database) { try Readouts.exerciseHistory($0, id: "bench", now: now) }?.canDelete == false)
    #expect(try read(database) { try Readouts.exerciseHistory($0, id: "fly", now: now) }?.canDelete == true)
  }

  @Test func deleteTakesItOffItsTemplateAndFreezesTheWorkouts() throws {
    let database = try withFly()
    try database.deleteExercise(id: "fly", now: now)
    #expect(try read(database) { try Readouts.exerciseHistory($0, id: "fly", now: now) } == nil)
    let template = try #require(try read(database) { try Readouts.template($0, id: "t1") })
    #expect(template.items.map(\.exercise.id) == ["bench", "row"])
    // Each workout following Full Body keeps the list it had.
    let lists = try read(database) { try String.fetchAll($0, sql: "SELECT exercise_ids FROM workout_sessions WHERE template_id = 't1'") }
    #expect(lists == Array(repeating: #"["bench","row","fly"]"#, count: 3))
  }
}
