// A workout's sets saved (moved from TrainWrites.swift to keep it short):
// the screen's save, the range checks every saved set passes, and the
// replace the Watch's saves share. A set the screen refuses
// (docs/audit-save-failures-plan.md step 1) keeps its stored version while
// the rest of the workout saves.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// Saves a workout's sets: every set of the session replaced by `sets`,
  /// ids kept. `refused`: the rows the screen shows as not saved
  /// (`SessionSets.refusals`); each keeps its stored numbers at the
  /// screen's position, and a new one isn't saved. `finishedAt` from Done.
  /// `seen`: what the screen has shown of a Watch workout; the Watch's
  /// changes it hasn't taken in yet are kept, not saved over
  /// (`keepingWatchChanges`).
  public func saveSessionSets(
    sessionId: String, sets: [SetInput], refused: Set<String> = [], finishedAt: String? = nil, seen: WatchSeen? = nil,
    now: Date = Date()
  ) throws {
    let userId = userId
    try writer.write { db in
      try Self.saveSessionSets(
        db, userId: userId, sessionId: sessionId, sets: sets, refused: refused, finishedAt: finishedAt, seen: seen, now: now)
    }
  }

  /// saveSessionSets' body on an open write (a workout's exercise change
  /// saves its sets with its list: JointWrites.swift).
  static func saveSessionSets(
    _ db: Database, userId: String, sessionId: String, sets: [SetInput], refused: Set<String>, finishedAt: String?,
    seen: WatchSeen?, now: Date
  ) throws {
    try checkSets(sets.filter { !refused.contains($0.id) })
    // Before the Watch merge, so a Watch workout doesn't mark the stored set removed.
    let sets = try storedForRefused(db, sessionId: sessionId, sets: sets, refused: refused)
    let merged = try keepingWatchChanges(db, sessionId: sessionId, sets: sets, seen: seen)
    // Done on a workout that already ended keeps its end (2026-12-08 bug:
    // a finished workout of today, opened later, took Done's time). One
    // still running on the Watch always takes Done, so the Watch hears of it
    // even after its latest ✓ was undone.
    let stored = try String.fetchOne(db, sql: "SELECT finished_at FROM workout_sessions WHERE id = ?", arguments: [sessionId])
    let ended = SessionSets.isFinished(end: stored, ticks: merged.compactMap(\.done_at))
    let running = try watchState(db, sessionId) == "running"
    let finishedAt = ended && !running ? nil : finishedAt
    try stampWatchSave(db, sessionId: sessionId, sets: merged, finishedAt: finishedAt, seen: seen, now: now)
    try replaceSets(db, userId: userId, sessionId: sessionId, sets: merged, finishedAt: finishedAt, now: now)
  }

  /// Each refused row as its stored version at the screen's position and
  /// exercise; a refused row with none is left out.
  static func storedForRefused(_ db: Database, sessionId: String, sets: [SetInput], refused: Set<String>) throws -> [SetInput] {
    guard !refused.isEmpty else { return sets }
    var stored: [String: Row] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT * FROM sets WHERE session_id = ?", arguments: [sessionId]) {
      stored[r["id"]] = r
    }
    return sets.compactMap { s in
      guard refused.contains(s.id) else { return s }
      guard let r = stored[s.id] else { return nil }
      return SetInput(
        id: s.id, exercise_id: s.exercise_id, position: s.position, reps: r["reps"], weight_kg: r["weight_kg"],
        is_warmup: r["is_warmup"], rir: r["rir"], done_at: r["done_at"])
    }
  }

  /// The range checks every saved set passes (the phone's screen and the
  /// Watch's workouts): a value out of range is refused, never clamped. The
  /// Watch shows this wording, so kg and reps keep one message.
  static func checkSets(_ sets: [SetInput]) throws {
    for s in sets {
      guard let r = SessionSets.refusal(s) else { continue }
      throw InputError(description: r.field == .rir ? r.message : "A set's numbers are out of range")
    }
  }

  /// A workout's sets replaced, and its start, end and plan as they follow.
  static func replaceSets(_ db: Database, userId: String, sessionId: String, sets: [SetInput], finishedAt: String?, now: Date)
    throws
  {
    let stamp = Stored.iso(now)
    let keep = Set(sets.map(\.id))
    for id in try String.fetchAll(db, sql: "SELECT id FROM sets WHERE session_id = ?", arguments: [sessionId])
    where !keep.contains(id) {
      try db.execute(sql: "DELETE FROM sets WHERE id = ?", arguments: [id])
    }
    for s in sets {
      try db.execute(
        sql: """
          INSERT INTO sets (id, user_id, session_id, exercise_id, position, reps, weight_kg, is_warmup, rir,
            created_at, done_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT (id) DO UPDATE SET session_id = excluded.session_id, exercise_id = excluded.exercise_id,
            position = excluded.position, reps = excluded.reps, weight_kg = excluded.weight_kg, is_warmup = excluded.is_warmup,
            rir = excluded.rir, done_at = excluded.done_at, updated_at = excluded.updated_at
          """,
        arguments: [
          s.id, userId, sessionId, s.exercise_id, s.position, s.reps, s.weight_kg, s.is_warmup, s.rir, stamp, s.done_at, stamp,
        ])
    }
    guard let session = try Row.fetchOne(
      db, sql: "SELECT template_id, started_at, finished_at, plan FROM workout_sessions WHERE id = ?", arguments: [sessionId])
    else { return }
    let done = sets.compactMap { $0.done_at.flatMap(parseMs) }
    let startedAt: String? = done.min().map { isoString(ms: $0) } ?? session["started_at"]
    var finished: String? = session["finished_at"]
    if let finishedAt {
      finished = finishedAt
    } else if let last = done.max() {
      let prev = (finished.flatMap(parseMs)) ?? -Double.infinity
      finished = last > prev ? isoString(ms: last) : finished
    }
    var plan: String? = session["plan"]
    if plan == nil, let template: String = session["template_id"] {
      let items = try Row.fetchAll(
        db,
        sql: "SELECT exercise_id, position, target_sets, rep_low, rep_high FROM template_exercises WHERE template_id = ? ORDER BY position",
        arguments: [template]
      ).map { r -> [String: Any] in
        [
          "exercise_id": r["exercise_id"] as String, "position": r["position"] as Int,
          "target_sets": r["target_sets"] as Int, "rep_low": r["rep_low"] as Int, "rep_high": r["rep_high"] as Int,
        ]
      }
      if !items.isEmpty { plan = try jsonText(items) }
    }
    try db.execute(
      sql: "UPDATE workout_sessions SET started_at = ?, finished_at = ?, plan = ?, updated_at = ? WHERE id = ?",
      arguments: [startedAt, finished, plan, stamp, sessionId])
  }
}
