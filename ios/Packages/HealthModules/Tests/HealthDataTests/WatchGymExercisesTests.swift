// Exercises made on the Watch, taken in by the phone
// (docs/watch-new-exercise-plan.md step 2), on the Gym seed of TrainTests
// (`gym()`). Expected values by hand: the plan's rules stated in each test.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

/// 2026-11-08T10:00:00Z, the morning after the seed's last workout.
private let start = Date(timeIntervalSince1970: 1_794_132_000)
private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

private func count(_ d: LocalDatabase, _ sql: String) throws -> Int { try d.writer.read { try Int.fetchOne($0, sql: sql) ?? 0 } }

private let hipThrust = WatchNewExercise(
  id: "n1", name: "Hip thrust", muscles: ExerciseMuscles(primary: "Glutes", secondary: ["Hamstrings"], shares: ["Hamstrings": 0.25]),
  equipment: "Barbell")

/// An empty workout started on the Watch with `made` made in it; the first
/// one's first set logged 10 x 60 when `log`.
private func workout(_ made: [WatchNewExercise], log: Bool = true) throws -> WatchWorkout {
  var w = WatchWorkout(id: "ww", templateId: nil, startedAt: start, exerciseIds: [], exercisesChangedAt: start)
  for e in made { w = WatchGym.makeExercise(w, e, at: at(1)) }
  guard log, let first = made.first else { return w }
  return try #require(
    WatchGym.logSet(
      w, SetPlace(exerciseId: first.id, index: 0), draft: SetDraft(kg: 60, reps: 10), hint: nil, showRir: false, at: at(5)))
}

/// The exercises row without its times.
private func exerciseRow(_ d: LocalDatabase, _ id: String) throws -> String? {
  try d.writer.read { db in
    try Row.fetchOne(
      db,
      sql: """
        SELECT name, muscle_group, equipment, is_dumbbell, increment_kg, rest_seconds, note, secondary_muscles, secondary_shares
        FROM exercises WHERE id = ?
        """, arguments: [id]
    ).map { $0.description }
  }
}

@Suite struct WatchGymExercisesTests {
  @Test func madeAndItsSetsSavedAsTheFormWould() throws {
    let d = try gym()
    #expect(try d.applyWatchWorkout(try workout([hipThrust]), now: at(6)) == .applied)
    #expect(try count(d, "SELECT COUNT(*) FROM sets WHERE session_id = 'ww' AND exercise_id = 'n1'") == 1)
    // The phone's form making the same exercise writes the same row.
    let form = try gym()
    try form.createExercise(
      NewExercise(
        id: "n1", name: "Hip thrust", muscleGroup: "Glutes", secondaryMuscles: ["Hamstrings"],
        secondaryShares: ["Hamstrings": 0.25], equipment: "Barbell", incrementKg: Equipment.step("Barbell")),
      now: at(6))
    let made = try #require(try exerciseRow(d, "n1"))
    #expect(made == (try exerciseRow(form, "n1")))
    #expect(made.contains(#"secondary_shares:"{\"Hamstrings\":0.25}""#))
    // Then it's in the snapshot the Watch trains from.
    #expect(try d.watchGymSnapshot(now: at(7)).exercise("n1")?.name == "Hip thrust")
  }

  @Test func theNamesGuessIsLeftToTheName() throws {
    let d = try gym()
    let guessed = WatchNewExercise(id: "n2", name: "Leg curl", muscles: Muscles.guess("Leg curl"), equipment: "Machine")
    #expect(try d.applyWatchWorkout(try workout([guessed]), now: at(6)) == .applied)
    // As the form with no muscles picked: secondary_muscles null.
    #expect(try exerciseRow(d, "n2")?.contains("secondary_muscles:NULL") == true)
  }

  @Test func aSecondSendMakesNothing() throws {
    let d = try gym()
    let w = try workout([hipThrust])
    _ = try d.applyWatchWorkout(w, now: at(6))
    try d.writer.write { try $0.execute(sql: "UPDATE exercises SET name = 'Hip thrust (renamed)' WHERE id = 'n1'") }
    // The same copy again, then a later one: the phone's rename stays.
    _ = try d.applyWatchWorkout(w, now: at(7))
    _ = try d.applyWatchWorkout(WatchGym.finish(w, at: at(8)), now: at(8))
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'n1'") == 1)
    #expect(try exerciseRow(d, "n1")?.contains("Hip thrust (renamed)") == true)
  }

  @Test func deletedOnThePhoneThenResentIsRefused() throws {
    let d = try gym()
    // Made with no set logged, so the phone may delete it.
    let empty = try workout([hipThrust], log: false)
    #expect(try d.applyWatchWorkout(empty, now: at(6)) == .applied)
    try d.deleteExercise(id: "n1", now: at(7))
    // A later copy with a set on it: not made again, refused.
    let logged = try workout([hipThrust])
    #expect(try d.applyWatchWorkout(logged, now: at(8)) == .refused("an exercise in it was deleted on the iPhone."))
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'n1'") == 0)
    #expect(try count(d, "SELECT COUNT(*) FROM sets WHERE session_id = 'ww'") == 0)
  }

  @Test func aBadSecondExerciseRefusesTheWholeWorkout() throws {
    let d = try gym()
    var w = try workout([hipThrust])
    // An older Watch let a bad name through: written into the copy by hand.
    let bad = WatchNewExercise(id: "n3", name: String(repeating: "x", count: 121), muscles: hipThrust.muscles, equipment: "Barbell")
    w.newExercises?.append(bad)
    w.exerciseIds.append("n3")
    guard case .refused(let reason) = try d.applyWatchWorkout(w, now: at(6)) else {
      Issue.record("not refused")
      return
    }
    #expect(reason == "a new exercise: name: 1–120 characters.")
    // Nothing written: not the good one, not its mark, not the sets.
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id IN ('n1', 'n3')") == 0)
    #expect(try count(d, "SELECT COUNT(*) FROM local_watch_made_exercises") == 0)
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'ww'") == 0)
  }

  @Test func theNextWorkoutArrivingFirstMakesItOnce() throws {
    let d = try gym()
    let first = try workout([hipThrust])
    // The next workout, reusing it from + Add exercise, reaches the phone first.
    var second = WatchWorkout(id: "ww2", templateId: nil, startedAt: at(60), exerciseIds: [], exercisesChangedAt: at(60))
    second = WatchGym.add(second, "n1", made: WatchGym.madeExercises([first], snapshot: nil), at: at(61))
    second = try #require(
      WatchGym.logSet(
        second, SetPlace(exerciseId: "n1", index: 0), draft: SetDraft(kg: 70, reps: 8), hint: nil, showRir: false, at: at(65)))
    #expect(try d.applyWatchWorkout(second, now: at(66)) == .applied)
    #expect(try d.applyWatchWorkout(first, now: at(67)) == .applied)
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'n1'") == 1)
    #expect(try count(d, "SELECT COUNT(*) FROM sets WHERE exercise_id = 'n1'") == 2)
  }

  @Test func aRefusedSetMakesNoExercise() throws {
    let d = try gym()
    var w = try workout([hipThrust])
    w.sets[0].row.reps = "5000"
    guard case .refused = try d.applyWatchWorkout(w, now: at(6)) else {
      Issue.record("not refused")
      return
    }
    #expect(try count(d, "SELECT COUNT(*) FROM exercises WHERE id = 'n1'") == 0)
    #expect(try count(d, "SELECT COUNT(*) FROM local_watch_made_exercises") == 0)
  }
}
