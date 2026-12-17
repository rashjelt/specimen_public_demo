// Exercises made on the Watch, taken in with their workout
// (docs/watch-new-exercise-plan.md step 2): checked with the phone's form
// rules before anything is written, made with the form's insert, and each
// id recorded in a phone-only table so a late copy never makes one again
// after it was deleted on the phone. The take-in's refusal lives here too.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  static func registerWatchMadeExercises(in m: inout DatabaseMigrator) {
    m.registerMigration("watch made exercises") { db in
      try db.execute(
        sql: """
          -- Every exercise id a Watch workout made here, kept after the
          -- exercise is deleted.
          CREATE TABLE local_watch_made_exercises (exercise_id TEXT PRIMARY KEY NOT NULL);
          """)
    }
  }

  /// As the phone's New exercise form would send it: the muscles left to
  /// the name's guess when they are the guess (`secondary_muscles` nil),
  /// else the ones picked with their shares; the equipment's weight step.
  static func newExercise(_ e: WatchNewExercise) -> NewExercise {
    let guessed = e.muscles == Muscles.guess(e.name)
    return NewExercise(
      id: e.id, name: e.name, muscleGroup: e.muscles.primary, secondaryMuscles: guessed ? nil : e.muscles.secondary,
      secondaryShares: guessed ? nil : e.muscles.shares, equipment: e.equipment, incrementKg: Equipment.step(e.equipment))
  }

  /// The workout's exercises still to make: never made here before (one
  /// made and deleted since stays deleted). A bad one refuses the whole
  /// workout with the form's reason, so nothing is written.
  static func exercisesToMake(_ db: Database, _ w: WatchWorkout) throws -> (make: [NewExercise], refusal: String?) {
    let all = w.newExercises ?? []
    if all.isEmpty { return ([], nil) }
    let madeBefore = try String.fetchSet(db, sql: "SELECT exercise_id FROM local_watch_made_exercises")
    let make = all.filter { !madeBefore.contains($0.id) }.map(newExercise)
    for e in make {
      do {
        try TrainChecks.check(e)
      } catch let error as InputError {
        let reason = error.description.hasSuffix(".") ? error.description : error.description + "."
        return (make, "a new exercise: " + afterColon(reason))
      }
    }
    return (make, nil)
  }

  /// Why the phone refuses these sets, nil when it takes them: the range
  /// checks of `saveSessionSets`, and every set's exercise still on the phone.
  /// `making`: the workout's new exercises, known once made.
  static func refusal(_ db: Database, _ inputs: [SetInput], making: Set<String> = []) throws -> String? {
    do {
      try checkSets(inputs)
    } catch let e as InputError {
      return afterColon(e.description.hasSuffix(".") ? e.description : e.description + ".")
    }
    let known = try String.fetchSet(db, sql: "SELECT id FROM exercises").union(making)
    if inputs.contains(where: { !known.contains($0.exercise_id) }) { return "an exercise in it was deleted on the iPhone." }
    return nil
  }

  /// The Watch shows a reason after a colon ("…couldn't save this workout: a set's numbers…"),
  /// lowercase there like the app's other "…: try again.", ending with a stop (the phone's
  /// own text has none). "RIR must…" keeps its capitals.
  static func afterColon(_ s: String) -> String {
    let word = s.prefix(while: \.isLetter)
    guard let first = s.first, !(word.count > 1 && word.allSatisfy(\.isUppercase)) else { return s }
    return first.lowercased() + s.dropFirst()
  }

  static func makeExercises(_ db: Database, _ make: [NewExercise], userId: String, now: Date) throws {
    for e in make {
      try insertExercise(db, e, userId: userId, now: now)
      try db.execute(sql: "INSERT OR IGNORE INTO local_watch_made_exercises (exercise_id) VALUES (?)", arguments: [e.id])
    }
  }
}
