// Several workout templates (2026-11-12, docs/train-templates-plan.md →
// Step 1): make, rename, archive and delete a template and set a workout's
// template. Duplicate and Save as template are composed from these bodies
// and Gym's in one transaction (JointWrites.swift).
import Foundation
import GRDB
import HealthCore

extension TrainChecks {
  /// A template's name, trimmed: 1–120 characters.
  public static func templateName(_ name: String) throws -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed.count > 120 { throw InputError(description: "Name: 1–120 characters") }
    return trimmed
  }
}

extension LocalDatabase {
  /// A new, empty template with the phone's id; returns the id.
  @discardableResult
  public func createTemplate(name: String, now: Date = Date()) throws -> String {
    let userId = userId
    return try writer.write { db in try Self.createTemplate(db, userId: userId, name: name, now: now) }
  }

  static func createTemplate(_ db: Database, userId: String, name: String, now: Date) throws -> String {
    let clean = try TrainChecks.templateName(name)
    let id = UUID().uuidString.lowercased()
    let at = Stored.iso(now)
    try db.execute(
      sql: """
        INSERT INTO workout_templates (id, user_id, name, created_at, updated_at, change_xid)
        VALUES (?, ?, ?, ?, ?, 0)
        """, arguments: [id, userId, clean, at, at])
    return id
  }

  /// A template's name.
  public func renameTemplate(id: String, name: String, now: Date = Date()) throws {
    let clean = try TrainChecks.templateName(name)
    try writer.write { db in
      try db.execute(
        sql: "UPDATE workout_templates SET name = ?, updated_at = ? WHERE id = ?", arguments: [clean, Stored.iso(now), id])
    }
  }

  /// Deletes a template: each workout following it keeps its exercise list
  /// (frozen first, while the workouts still link to it), every workout
  /// done from it loses the link, its rows go. Logged sets are never touched.
  public func deleteTemplate(id: String, now: Date = Date()) throws {
    try writer.write { db in
      try Self.freezeSessions(db, templateId: id)
      try db.execute(sql: "DELETE FROM template_exercises WHERE template_id = ?", arguments: [id])
      try db.execute(
        sql: "UPDATE workout_sessions SET template_id = NULL, updated_at = ? WHERE template_id = ?",
        arguments: [Stored.iso(now), id])
      try db.execute(sql: "DELETE FROM workout_templates WHERE id = ?", arguments: [id])
    }
  }

  /// Archive template (2026-11-12): it leaves Gym's chips and comes back
  /// with Restore. Its exercises stay, and the workouts done from it keep
  /// their link, so they keep its name as their title.
  public func setTemplateArchived(id: String, archived: Bool, now: Date = Date()) throws {
    try setArchived(table: "workout_templates", id: id, archived: archived, now: now)
  }

  /// The template a workout belongs to (nil: none).
  public func setSessionTemplate(sessionId: String, templateId: String?, now: Date = Date()) throws {
    try writer.write { db in try Self.setSessionTemplate(db, sessionId: sessionId, templateId: templateId, now: now) }
  }

  static func setSessionTemplate(_ db: Database, sessionId: String, templateId: String?, now: Date) throws {
    try db.execute(
      sql: "UPDATE workout_sessions SET template_id = ?, updated_at = ? WHERE id = ?",
      arguments: [templateId, Stored.iso(now), sessionId])
  }

  /// The template's exercises in this order (a workout's Reorder,
  /// 2026-11-12; `SessionSets.templateOrder` gives it): positions 0, 1, …
  /// in the new order. Exercises not named keep their order after the
  /// named ones. The first update freezes the workouts that follow the
  /// template without a list of their own (its trigger).
  public func setTemplateOrder(templateId: String, exerciseIds: [String], now: Date = Date()) throws {
    try writer.write { db in
      let rows = try Row.fetchAll(
        db, sql: "SELECT id, exercise_id, position FROM template_exercises WHERE template_id = ? ORDER BY position, id",
        arguments: [templateId]
      ).map { (id: $0["id"] as String, exercise: $0["exercise_id"] as String, position: $0["position"] as Int) }
      // The first row of each exercise, and the rows named, by key: one
      // pass each instead of a search per exercise.
      var firstRow: [String: (id: String, exercise: String, position: Int)] = [:]
      for r in rows where firstRow[r.exercise] == nil { firstRow[r.exercise] = r }
      let named = exerciseIds.compactMap { firstRow[$0] }
      let namedIds = Set(named.map(\.id))
      let ordered = named + rows.filter { !namedIds.contains($0.id) }
      for (position, row) in ordered.enumerated() where row.position != position {
        try db.execute(sql: "UPDATE template_exercises SET position = ? WHERE id = ?", arguments: [position, row.id])
      }
    }
  }

  // Duplicate and Save as template, each one transaction: JointWrites.swift.

  /// An exercise the user has, at the end of a template; its sets and reps
  /// are set only when they differ from the standard 3 × 8–12.
  public func addToTemplate(_ templateId: String, exerciseId: String, numbers: TemplateNumbers = .standard, now: Date = Date())
    throws
  {
    let userId = userId
    try writer.write { db in
      try Self.addToTemplate(db, userId: userId, templateId, exerciseId: exerciseId, numbers: numbers, now: now)
    }
  }

  static func addToTemplate(
    _ db: Database, userId: String, _ templateId: String, exerciseId: String, numbers: TemplateNumbers, now: Date
  ) throws {
    try TrainChecks.template(numbers)
    guard let row = try changeTemplateExercise(db, userId: userId, templateId: templateId, from: nil, to: exerciseId, now: now)
    else { return }
    if numbers != .standard { try updateTemplateExercise(db, id: row, numbers: numbers, now: now) }
  }
}

extension TemplateNumbers {
  /// What changeTemplateExercise gives an added row.
  public static let standard = TemplateNumbers(targetSets: 3, repLow: 8, repHigh: 12)
}

extension Readouts {
  /// A workout's exercises in its order, each with its working sets.
  static func workoutPlan(_ db: Database, sessionId: String) throws -> [(exerciseId: String, workingSets: Int)] {
    guard let s = try Row.fetchOne(db, sql: "SELECT exercise_ids FROM workout_sessions WHERE id = ?", arguments: [sessionId])
    else { throw InputError(description: "This workout was deleted") }
    var withSets: [String] = []
    var seen = Set<String>()
    var working: [String: Int] = [:]
    for r in try Row.fetchAll(
      db, sql: "SELECT exercise_id, is_warmup FROM sets WHERE session_id = ? ORDER BY position", arguments: [sessionId])
    {
      let e: String = r["exercise_id"]
      if seen.insert(e).inserted { withSets.append(e) }
      if !(r["is_warmup"] as Bool) { working[e, default: 0] += 1 }
    }
    let known = Set(try String.fetchAll(db, sql: "SELECT id FROM exercises"))
    let ids = SessionSets.sessionExerciseIds(own: list(s["exercise_ids"]), template: [], withSets: withSets, known: known)
    return ids.map { ($0, working[$0] ?? 0) }
  }
}
