// Gym's writes: workouts and their sets, a workout's own exercise list,
// template rows and exercises' settings. Each runs in one transaction on the
// phone's database; its trigger freezes a workout's list before its
// template's exercises change.
import Foundation
import GRDB
import HealthCore

public struct NewExercise: Codable, Equatable, Sendable {
  public let id: String
  public let name: String
  public let muscle_group: String
  /// nil: guessed from the name.
  public let secondary_muscles: [String]?
  /// A muscle's share of a set (1, ¾, ½ or ¼); nil: the list's shares by
  /// name, else ½ each.
  public let secondary_shares: [String: Double]?
  public let equipment: String
  public let is_dumbbell: Bool
  public let increment_kg: Double

  public init(
    id: String = UUID().uuidString.lowercased(), name: String, muscleGroup: String, secondaryMuscles: [String]?,
    secondaryShares: [String: Double]? = nil, equipment: String, incrementKg: Double
  ) {
    self.id = id
    self.name = name
    self.muscle_group = muscleGroup
    self.secondary_muscles = secondaryMuscles
    self.secondary_shares = secondaryShares
    self.equipment = equipment
    self.is_dumbbell = Equipment.isDumbbell(equipment)
    self.increment_kg = incrementKg
  }
}

/// An exercise's settings change: either part may be left out; a note
/// may be null (cleared).
public struct ExerciseSettingsPatch: Equatable, Sendable {
  public var restSeconds: Int?
  /// .some(nil) clears the note; nil leaves it.
  public var note: String??

  public init(restSeconds: Int? = nil, note: String?? = nil) {
    self.restSeconds = restSeconds
    self.note = note
  }
}

public struct TemplateNumbers: Codable, Equatable, Sendable {
  public let target_sets: Int
  public let rep_low: Int
  public let rep_high: Int
  public init(targetSets: Int, repLow: Int, repHigh: Int) {
    target_sets = targetSets
    rep_low = repLow
    rep_high = repHigh
  }
}

/// The input checks: a value out of range is refused, never clamped.
public enum TrainChecks {
  public static let equipment = Equipment.all

  /// Only known muscles, without the primary or duplicates.
  public static func cleanMuscles(_ primary: String, _ secondary: [String]) -> [String] {
    var out: [String] = []
    for m in secondary where Muscles.all.contains(m) && m != primary && !out.contains(m) { out.append(m) }
    return out
  }

  /// Each share is 1, ¾, ½ or ¼ and belongs to a muscle in the list (the
  /// server refuses anything else).
  static func shares(_ shares: [String: Double], secondary: [String]) throws {
    for (muscle, share) in shares
    where !(share == Muscles.fullShare || Muscles.shareSteps.contains(share)) || !secondary.contains(muscle) {
      throw InputError(description: "A muscle's share must be 1, ¾, ½ or ¼")
    }
  }

  /// What to store: nil when the shares are the defaults (the list's for
  /// this name, else ½ each), so a later change to the list reaches the
  /// exercise; else every listed muscle's share.
  static func storedShares(name: String, muscles m: ExerciseMuscles) -> [String: Double]? {
    let byDefault = ExerciseMuscles(
      primary: m.primary, secondary: m.secondary, shares: ExerciseCatalog.shares(forName: name) ?? [:])
    if byDefault.shares == m.shares { return nil }
    return Dictionary(uniqueKeysWithValues: m.secondary.map { ($0, m.share($0)) })
  }

  static func check(_ e: NewExercise) throws {
    _ = try exerciseName(e.name)
    if !Muscles.all.contains(e.muscle_group) { throw InputError(description: "Pick a muscle") }
    if let shares = e.secondary_shares {
      try Self.shares(shares, secondary: cleanMuscles(e.muscle_group, e.secondary_muscles ?? []))
    }
    if !equipment.contains(e.equipment) { throw InputError(description: "Pick the equipment") }
    try increment(e.increment_kg)
  }

  /// An exercise's name, trimmed: 1–120 characters (`ExerciseName`, the Watch's rule too).
  static func exerciseName(_ name: String) throws -> String {
    guard let trimmed = ExerciseName.clean(name) else {
      throw InputError(description: "Name: 1–\(ExerciseName.maxLength) characters")
    }
    return trimmed
  }

  static func increment(_ kg: Double) throws {
    if !(kg >= 0 && kg <= 100) { throw InputError(description: "Increment must be between 0 and 100") }
  }

  static func template(_ n: TemplateNumbers) throws {
    if !(1...20).contains(n.target_sets) { throw InputError(description: "Sets must be between 1 and 20") }
    if !(1...100).contains(n.rep_low) || !(1...100).contains(n.rep_high) {
      throw InputError(description: "Reps must be between 1 and 100")
    }
    if n.rep_low > n.rep_high { throw InputError(description: "Rep range is upside down") }
  }
}

// MARK: - Local writes

extension LocalDatabase {
  /// JSON text as an array or JSON column stores it.
  static func jsonText(_ value: Any) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]), as: UTF8.self)
  }

  /// Each workout following the template keeps its exercise list as it is
  /// now. The template_exercises triggers do this for a change to one of its
  /// rows; deleting the template itself calls it first.
  static func freezeSessions(_ db: Database, templateId: String) throws {
    let list = try String.fetchAll(
      db, sql: "SELECT exercise_id FROM template_exercises WHERE template_id = ? ORDER BY position, id",
      arguments: [templateId])
    try db.execute(
      sql: "UPDATE workout_sessions SET exercise_ids = ? WHERE template_id = ? AND exercise_ids IS NULL",
      arguments: [try jsonText(list), templateId])
  }

  /// Starts a workout on the phone and returns its id.
  public func startSession(templateId: String?, now: Date = Date()) throws -> String {
    let id = UUID().uuidString.lowercased()
    let at = Stored.iso(now)
    let userId = userId
    try writer.write { db in
      try db.execute(
        sql: """
          INSERT INTO workout_sessions (id, user_id, template_id, performed_at, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, 0)
          """, arguments: [id, userId, templateId, at, at, at])
    }
    return id
  }

  // A workout's sets saved: SessionSetWrites.swift.

  /// This workout's own exercise list.
  public func setSessionExercises(sessionId: String, exerciseIds: [String], now: Date = Date()) throws {
    try writer.write { db in try Self.setSessionExercises(db, sessionId: sessionId, exerciseIds: exerciseIds, now: now) }
  }

  static func setSessionExercises(_ db: Database, sessionId: String, exerciseIds: [String], now: Date) throws {
    try db.execute(
      sql: "UPDATE workout_sessions SET exercise_ids = ?, updated_at = ? WHERE id = ?",
      arguments: [try jsonText(exerciseIds), Stored.iso(now), sessionId])
    try stampWatchList(db, sessionId: sessionId, now: now)
  }

  /// "… and update template": `from` becomes `to` in its place, `to` only
  /// is added at the end, `from` only is removed.
  /// Returns the added row's id, if one is added.
  @discardableResult
  public func changeTemplateExercise(templateId: String, from: String?, to: String?, now: Date = Date()) throws -> String? {
    let userId = userId
    return try writer.write { db in
      try Self.changeTemplateExercise(db, userId: userId, templateId: templateId, from: from, to: to, now: now)
    }
  }

  static func changeTemplateExercise(
    _ db: Database, userId: String, templateId: String, from: String?, to: String?, now: Date
  ) throws -> String? {
    if from == nil && to == nil { throw InputError(description: "Nothing to change") }
    let row = { (exercise: String) in
      try String.fetchOne(
        db, sql: "SELECT id FROM template_exercises WHERE template_id = ? AND exercise_id = ?",
        arguments: [templateId, exercise])
    }
    if let to, try row(to) != nil {
      if let from, from != to, let old = try row(from) {
        try db.execute(sql: "DELETE FROM template_exercises WHERE id = ?", arguments: [old])
      }
    } else if let from, let to, let old = try row(from) {
      try db.execute(
        sql: "UPDATE template_exercises SET exercise_id = ?, updated_at = ? WHERE id = ?", arguments: [to, Stored.iso(now), old])
    } else if let to {
      let newId = UUID().uuidString.lowercased()
      let next = try Int.fetchOne(
        db, sql: "SELECT COALESCE(MAX(position) + 1, 0) FROM template_exercises WHERE template_id = ?",
        arguments: [templateId]) ?? 0
      try db.execute(
        sql: """
          INSERT INTO template_exercises (id, user_id, template_id, exercise_id, position, target_sets, rep_low, rep_high,
            updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, 3, 8, 12, ?, 0)
          """, arguments: [newId, userId, templateId, to, next, Stored.iso(now)])
      return newId
    } else if let from, let old = try row(from) {
      try db.execute(sql: "DELETE FROM template_exercises WHERE id = ?", arguments: [old])
    }
    return nil
  }

  /// A new exercise, with the phone's id.
  public func createExercise(_ e: NewExercise, now: Date = Date()) throws {
    try TrainChecks.check(e)
    let userId = userId
    try writer.write { db in try Self.insertExercise(db, e, userId: userId, now: now) }
  }

  /// `createExercise`'s insert, inside a write already open (a Watch
  /// workout's take-in makes its new exercises with it). Checked first.
  static func insertExercise(_ db: Database, _ e: NewExercise, userId: String, now: Date) throws {
    let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let secondary = e.secondary_muscles.map { TrainChecks.cleanMuscles(e.muscle_group, $0) }
    // Shares only with a muscle list: without one, both come from the name.
    let stored = e.secondary_shares.flatMap { shares in
      secondary.flatMap {
        TrainChecks.storedShares(
          name: name, muscles: ExerciseMuscles(primary: e.muscle_group, secondary: $0, shares: shares))
      }
    }
    let at = Stored.iso(now)
    try db.execute(
      sql: """
        INSERT OR IGNORE INTO exercises (id, user_id, name, muscle_group, equipment, is_dumbbell, increment_kg, created_at,
          rest_seconds, note, secondary_muscles, secondary_shares, updated_at, change_xid)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, 0)
        """,
      arguments: [
        e.id, userId, name, e.muscle_group, e.equipment,
        e.is_dumbbell, e.increment_kg, at, RestTimer.defaultSeconds,
        try secondary.map { try Self.jsonText($0) }, try stored.map { try Self.jsonText($0) }, at,
      ])
  }

  /// An exercise's rest time and note.
  public func updateExerciseSettings(exerciseId: String, patch: ExerciseSettingsPatch, now: Date = Date()) throws {
    try writer.write { db in
      if let rest = patch.restSeconds {
        try db.execute(
          sql: "UPDATE exercises SET rest_seconds = ? WHERE id = ?", arguments: [RestTimer.stepRest(rest, 0), exerciseId])
      }
      if let note = patch.note {
        try db.execute(
          sql: "UPDATE exercises SET note = ? WHERE id = ?", arguments: [note.flatMap(RestTimer.cleanNote), exerciseId])
      }
    }
  }

  /// Deletes the workouts with no sets started before `startedBefore` (a
  /// workout is never kept without a set, 2026-11-11): the ones left by an
  /// app closed mid-workout, and those made before the rule. Returns how many.
  @discardableResult
  public func deleteEmptySessions(startedBefore: Date, now: Date = Date()) throws -> Int {
    try writer.write { db in
      try db.execute(
        sql: """
          DELETE FROM workout_sessions
          WHERE julianday(performed_at) < julianday(?) AND NOT EXISTS (SELECT 1 FROM sets s WHERE s.session_id = workout_sessions.id)
            AND id NOT IN (SELECT session_id FROM local_watch_workouts WHERE state = 'running')
          """, arguments: [Stored.iso(startedBefore)])
      return db.changesCount
    }
  }

  /// Deletes a workout and its sets.
  public func deleteSession(id: String, now: Date = Date()) throws {
    try writer.write { db in
      try db.execute(sql: "DELETE FROM sets WHERE session_id = ?", arguments: [id])
      try db.execute(sql: "DELETE FROM workout_sessions WHERE id = ?", arguments: [id])
      try Self.stampWatchDelete(db, sessionId: id, now: now)
    }
  }

  /// A template row's sets and rep range.
  public func updateTemplateExercise(id: String, numbers: TemplateNumbers, now: Date = Date()) throws {
    try TrainChecks.template(numbers)
    try writer.write { db in try Self.updateTemplateExercise(db, id: id, numbers: numbers, now: now) }
  }

  static func updateTemplateExercise(_ db: Database, id: String, numbers: TemplateNumbers, now: Date) throws {
    try db.execute(
      sql: "UPDATE template_exercises SET target_sets = ?, rep_low = ?, rep_high = ?, updated_at = ? WHERE id = ?",
      arguments: [numbers.target_sets, numbers.rep_low, numbers.rep_high, Stored.iso(now), id])
  }

  /// The weight step of the progression hint.
  public func updateExerciseIncrement(exerciseId: String, kg: Double, now: Date = Date()) throws {
    try TrainChecks.increment(kg)
    try writer.write { db in
      try db.execute(sql: "UPDATE exercises SET increment_kg = ? WHERE id = ?", arguments: [kg, exerciseId])
    }
  }

  /// The muscles an exercise trains and each one's share of a set; a muscle
  /// left out of `secondary` loses its share.
  public func updateExerciseMuscles(
    exerciseId: String, primary: String, secondary: [String], shares: [String: Double] = [:], now: Date = Date()
  ) throws {
    guard Muscles.all.contains(primary) else { throw InputError(description: "Pick a muscle") }
    let clean = TrainChecks.cleanMuscles(primary, secondary)
    let kept = shares.filter { clean.contains($0.key) }
    try TrainChecks.shares(kept, secondary: clean)
    let muscles = ExerciseMuscles(primary: primary, secondary: clean, shares: kept)
    try writer.write { db in
      guard let name = try String.fetchOne(db, sql: "SELECT name FROM exercises WHERE id = ?", arguments: [exerciseId])
      else { return }
      let stored = TrainChecks.storedShares(name: name, muscles: muscles)
      try db.execute(
        sql: "UPDATE exercises SET muscle_group = ?, secondary_muscles = ?, secondary_shares = ? WHERE id = ?",
        arguments: [primary, try Self.jsonText(clean), try stored.map { try Self.jsonText($0) }, exerciseId])
    }
  }

  /// One place up or down: swaps with its neighbour.
  public func moveTemplateExercise(id: String, up: Bool, now: Date = Date()) throws {
    try writer.write { db in
      guard let me = try Row.fetchOne(db, sql: "SELECT template_id, position FROM template_exercises WHERE id = ?", arguments: [id])
      else { return }
      let template: String = me["template_id"]
      let position: Int = me["position"]
      let other = try Row.fetchOne(
        db,
        sql: up
          ? """
            SELECT id, position FROM template_exercises WHERE template_id = ? AND (position < ? OR (position = ? AND id < ?))
            ORDER BY position DESC, id DESC LIMIT 1
            """
          : """
            SELECT id, position FROM template_exercises WHERE template_id = ? AND (position > ? OR (position = ? AND id > ?))
            ORDER BY position, id LIMIT 1
            """, arguments: [template, position, position, id])
      guard let other else { return }
      let otherId: String = other["id"]
      let otherPosition: Int = other["position"]
      try db.execute(sql: "UPDATE template_exercises SET position = ? WHERE id = ?", arguments: [otherPosition, id])
      try db.execute(sql: "UPDATE template_exercises SET position = ? WHERE id = ?", arguments: [position, otherId])
    }
  }

  /// Takes an exercise off the template.
  public func removeTemplateExercise(id: String, now: Date = Date()) throws {
    try writer.write { db in
      try db.execute(sql: "DELETE FROM template_exercises WHERE id = ?", arguments: [id])
    }
  }

  // A new exercise at the end of a template: JointWrites.swift.
}
