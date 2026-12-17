// An exercise's own edits (the exercise list, 2026-11-12,
// docs/train-templates-plan.md → Step 2): its name and equipment, and a
// delete only while it has no logged sets (sets.exercise_id cascades, so a
// delete would take its sets with it).
import Foundation
import GRDB
import HealthCore

extension Readouts {
  /// An exercise can be deleted: no set of it.
  static func exerciseDeletable(_ db: Database, id: String) throws -> Bool {
    try !Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM sets WHERE exercise_id = ?)", arguments: [id])!
  }
}

extension LocalDatabase {
  /// An exercise's name and equipment (`is_dumbbell` follows the equipment).
  /// A name another exercise already has is refused.
  public func updateExercise(id: String, name: String, equipment: String, now: Date = Date()) throws {
    let clean = try TrainChecks.exerciseName(name)
    guard Equipment.all.contains(equipment) else { throw InputError(description: "Pick the equipment") }
    try writer.write { db in
      let others = try String.fetchAll(db, sql: "SELECT name FROM exercises WHERE id <> ?", arguments: [id])
      if others.contains(where: { ExerciseCatalog.key($0) == ExerciseCatalog.key(clean) }) {
        throw InputError(description: "You already have an exercise called \(clean)")
      }
      try db.execute(
        sql: "UPDATE exercises SET name = ?, equipment = ?, is_dumbbell = ?, updated_at = ? WHERE id = ?",
        arguments: [clean, equipment, Equipment.isDumbbell(equipment), Stored.iso(now), id])
    }
  }

  /// Deletes an exercise with no logged sets: off every template (each
  /// workout following one keeps its list: the template_exercises trigger),
  /// then gone.
  public func deleteExercise(id: String, now: Date = Date()) throws {
    try writer.write { db in
      guard try Readouts.exerciseDeletable(db, id: id) else {
        throw InputError(description: "This exercise has logged sets, so it stays")
      }
      try db.execute(sql: "DELETE FROM template_exercises WHERE exercise_id = ?", arguments: [id])
      try db.execute(sql: "DELETE FROM exercises WHERE id = ?", arguments: [id])
    }
  }
}
