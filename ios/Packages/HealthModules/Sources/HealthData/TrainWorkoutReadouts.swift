// A workout and an exercise's history read from the phone's database
// (TrainReadouts.swift has the types and rows).
import Foundation
import GRDB
import HealthCore

extension Readouts {
  // MARK: - A workout

  /// Planned sets for an exercise the template doesn't have.
  static let offTemplateSets = 3
  static let priorSessions = 40

  static func session(_ db: Database, id: String, now: Date) throws -> SessionScreen? {
    guard let s = try Row.fetchOne(db, sql: "SELECT * FROM workout_sessions WHERE id = ?", arguments: [id]) else { return nil }
    let performedText: String = s["performed_at"]
    // The workout's own template; none when it has none or it was deleted.
    let all = try exercises(db)
    let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let template = try (s["template_id"] as String?).flatMap { try Self.templates(db, id: $0, known: byId).first }
    let onTemplate = Dictionary(template?.items.map { ($0.exercise.id, $0) } ?? [], uniquingKeysWith: { a, _ in a })
    let existing = try Row.fetchAll(db, sql: "SELECT * FROM sets WHERE session_id = ? ORDER BY position", arguments: [id])
    // The last 40 sessions before this one, newest first, sets by position.
    let prior = try Row.fetchAll(
      db,
      sql: """
        SELECT w.performed_at, s.exercise_id, s.reps, s.weight_kg, s.is_warmup, s.rir FROM
          (SELECT id, performed_at FROM workout_sessions WHERE julianday(performed_at) < julianday(?)
           ORDER BY julianday(performed_at) DESC LIMIT ?) w
        JOIN sets s ON s.session_id = w.id ORDER BY julianday(w.performed_at) DESC, s.position
        """, arguments: [performedText, priorSessions])
    // Grouped once by exercise (each keeps its order), not filtered again
    // for every exercise.
    let existingByEx = Dictionary(grouping: existing) { $0["exercise_id"] as String }
    let priorByEx = Dictionary(grouping: prior) { $0["exercise_id"] as String }

    let library = all.map { ex -> SessionExercise in
      let plan = onTemplate[ex.id]
      let rows = (existingByEx[ex.id] ?? []).map { r in
        SetRow(
          reps: String(r["reps"] as Int), kg: r["weight_kg"], isWarmup: r["is_warmup"],
          rir: (r["rir"] as Int?).map(String.init) ?? "", done: true, doneAt: r["done_at"], id: r["id"])
      }
      let forEx = priorByEx[ex.id] ?? []
      let previousDate: String? = forEx.first?["performed_at"]
      let previous = forEx.filter { ($0["performed_at"] as String) == previousDate }.map(metricSet)
      return SessionExercise(
        exercise: ex, targetSets: plan?.targetSets ?? offTemplateSets, existingRows: rows, previousSets: previous,
        previousDate: previousDate.flatMap(Timestamp.parse))
    }

    var withSets: [String] = []
    var seen = Set<String>()
    for r in existing {
      let e: String = r["exercise_id"]
      if seen.insert(e).inserted { withSets.append(e) }
    }
    let templateIds = template?.items.map(\.exercise.id) ?? []
    let exerciseIds = SessionSets.sessionExerciseIds(
      own: list(s["exercise_ids"]), template: templateIds, withSets: withSets, known: Set(all.map(\.id)))
    let p = try Row.fetchOne(db, sql: "SELECT rest_after_last_set, show_rir FROM profile LIMIT 1")
    let performed = Timestamp.parse(performedText)
    var screen = SessionScreen(
      id: id, templateId: template?.id, templateName: template?.name, performedAt: performed, finishedAt: (s["finished_at"] as String?).flatMap(Timestamp.parse),
      templateIds: templateIds, exerciseIds: exerciseIds, library: library, restAfterLastSet: p?["rest_after_last_set"] ?? false,
      // Off by default since 2026-11-13, as the server's column.
      showRir: p?["show_rir"] ?? false,
      recorded: performed.flatMap { try? recordedWorkout(db, near: $0) } ?? nil)
    screen.watch = try LocalDatabase.watchSessionState(db, id: id)
    return screen
  }

  /// The strength workout recorded within ±3 h of the session, Watch
  /// first, then the closest.
  static func recordedWorkout(_ db: Database, near start: Date) throws -> RecordedWorkout? {
    let s = epochMs(start)
    let priority = ["apple_health": 0, "manual": 1, "oura": 2]
    let near = try Row.fetchAll(
      db,
      sql: "SELECT source, started_at, duration_s, avg_hr, max_hr, active_kcal FROM workouts WHERE kind = 'strength' AND julianday(started_at) >= julianday(?)",
      arguments: [isoString(ms: s - 3 * Stats.hourMs)]
    ).compactMap { r -> (Row, Double)? in
      guard let t = (r["started_at"] as String?).flatMap(parseMs), abs(t - s) <= 3 * Stats.hourMs else { return nil }
      return (r, t)
    }.sorted { a, b in
      let pa = priority[a.0["source"] as String] ?? 9
      let pb = priority[b.0["source"] as String] ?? 9
      return pa != pb ? pa < pb : abs(a.1 - s) < abs(b.1 - s)
    }
    guard let (r, _) = near.first else { return nil }
    return RecordedWorkout(
      source: r["source"], durationS: r["duration_s"], avgHr: r["avg_hr"], maxHr: r["max_hr"], activeKcal: r["active_kcal"])
  }

  // MARK: - An exercise's history

  static func exerciseHistory(_ db: Database, id: String, now: Date) throws -> ExerciseHistory? {
    guard let r = try Row.fetchOne(db, sql: "SELECT * FROM exercises WHERE id = ?", arguments: [id]) else { return nil }
    var bySession: [String: (date: Date, sets: [MetricSet])] = [:]
    for s in try Row.fetchAll(
      db,
      sql: """
        SELECT w.id AS session_id, w.performed_at, s.reps, s.weight_kg, s.is_warmup, s.rir
        FROM sets s JOIN workout_sessions w ON w.id = s.session_id WHERE s.exercise_id = ? ORDER BY s.position
        """, arguments: [id])
    {
      let key: String = s["session_id"]
      guard let date = (s["performed_at"] as String?).flatMap(Timestamp.parse) else { continue }
      bySession[key, default: (date, [])].sets.append(metricSet(s))
    }
    let sessions = bySession.values.sorted { $0.date < $1.date }
    let factor = loadFactor(r)
    let vol = sessions.map { SessionValue(date: $0.date, value: Strength.volumeLoad($0.sets, factor: factor)) }
    let e1rm = sessions.map { SessionValue(date: $0.date, value: Strength.sessionE1rm($0.sets)) }
    return ExerciseHistory(
      exercise: exercise(r), sessions: sessions.count, volume: Strength.compareBlocks(vol, refDate: now),
      e1rm: Strength.compareBlocks(e1rm, refDate: now),
      chart: sessions.map {
        ExerciseChartPoint(date: $0.date, e1rm: Strength.sessionE1rm($0.sets).map(jsRound), top: Strength.topSetWeight($0.sets))
      }, canDelete: try exerciseDeletable(db, id: id))
  }
}
