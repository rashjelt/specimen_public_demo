// The phone's side of the Watch's gym workouts (docs/watch-gym-plan.md
// steps 1 and 2): the snapshot the Watch trains from, a workout arriving
// from the Watch merged per set with the phone's copy and saved through the
// range checks, and the phone's copy read back for sending (the marks a
// phone save leaves: WatchGymSaves.swift). The marks live in two phone-only
// tables (never sent to a server, never in MirrorSchema).
//
// Change times are stored as REAL seconds since 2001 (Date's own value), so
// a time read back is the exact Date the Watch sent: the merge and
// `WatchGym.sameContent` compare them for equality.
import Foundation
import GRDB
import HealthCore

/// A Watch workout as the phone's open workout screen needs to know it.
public struct WatchSessionState: Sendable, Equatable {
  /// Still running on the Watch: the screen never deletes it as empty.
  public let running: Bool
  /// When a copy from the Watch last changed it (seconds since 2001): the
  /// screen takes in the merged rows when this moves.
  public let appliedAt: Double
  /// Exercise id → the Watch's empty rows' set ids, in its order: the phone
  /// keeps no row without numbers, so the screen takes these ids for its
  /// planned rows (`WatchGym.screenRows`).
  public var planned: [String: [String]] = [:]
}

/// What the phone's workout screen has shown of a Watch workout: every set
/// id, the Watch change it last took in (`WatchSessionState.appliedAt`),
/// and the ids of the rows on it now, with or without numbers (nil: not
/// told, so no empty Watch row is marked removed).
public struct WatchSeen: Sendable, Equatable {
  public let ids: Set<String>
  public let takenAt: Double
  /// An empty Watch row lives only in `local_watch_sets`, and the save's
  /// sets drop rows without numbers: only this tells that one was removed.
  public let onScreen: Set<String>?
  public init(ids: Set<String>, takenAt: Double, onScreen: Set<String>? = nil) {
    self.ids = ids
    self.takenAt = takenAt
    self.onScreen = onScreen
  }
}

/// What applying a workout from the Watch did.
public enum WatchApplyResult: Sendable, Equatable {
  case applied
  /// Saved merged with the phone's edits (or Delete made on the phone):
  /// the phone's copy, for the Watch to take.
  case merged(WatchWorkout)
  /// Not saved: the reason (a value out of range, a deleted exercise).
  case refused(String)
  /// Not saved: begun before Delete all on this phone and not in this
  /// database (`WatchGym.phoneRefusesAsErased`).
  case erased
}

extension LocalDatabase {
  static func registerWatchGym(in m: inout DatabaseMigrator) {
    m.registerMigration("watch gym") { db in
      try db.execute(
        sql: """
          -- A workout started on the Watch: running, done or deleted (Delete
          -- is final: the row stays so an older copy can't bring it back),
          -- the change times of its list and Done, when a Watch copy last
          -- changed it, and whether a phone save changed it since it was
          -- last sent (phone_changed).
          CREATE TABLE local_watch_workouts (
            session_id TEXT PRIMARY KEY NOT NULL,
            state TEXT NOT NULL,
            started_at REAL NOT NULL,
            exercises_changed_at REAL NOT NULL,
            finished_at REAL,
            done_changed_at REAL,
            applied_at REAL NOT NULL,
            phone_changed INTEGER NOT NULL DEFAULT 0
          );
          -- Each set's last change (a removed one keeps its mark), and the
          -- Watch's empty planned rows, which the sets table never holds.
          CREATE TABLE local_watch_sets (
            set_id TEXT PRIMARY KEY NOT NULL,
            session_id TEXT NOT NULL,
            exercise_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            changed_at REAL NOT NULL,
            removed INTEGER NOT NULL DEFAULT 0
          );
          CREATE INDEX local_watch_sets_session ON local_watch_sets (session_id);
          """)
    }
    // A migration of its own: Simulators already ran "watch gym" without it.
    m.registerMigration("watch gym set applied") { db in
      // When a Watch copy last changed the set (0: the phone).
      try db.execute(sql: "ALTER TABLE local_watch_sets ADD COLUMN applied_at REAL NOT NULL DEFAULT 0")
    }
  }

  static func t(_ d: Date) -> Double { d.timeIntervalSinceReferenceDate }
  private static func date(_ t: Double) -> Date { Date(timeIntervalSinceReferenceDate: t) }

  // MARK: - The snapshot

  /// Last time's sets come from this many workouts back (as a workout's own
  /// screen reads them).
  static let snapshotSessions = Readouts.priorSessions

  public func watchGymSnapshot(now: Date = Date()) throws -> WatchGymSnapshot {
    try writer.read { db in try Self.watchGymSnapshot(db, now: now) }
  }

  static func watchGymSnapshot(_ db: Database, now: Date) throws -> WatchGymSnapshot {
    let exercises = try Readouts.exercises(db).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    // The last 40 workouts, newest first, not one still running on the
    // Watch (it is never its own last time); grouped once by exercise.
    let prior = try Row.fetchAll(
      db,
      sql: """
        SELECT w.performed_at, s.exercise_id, s.reps, s.weight_kg, s.is_warmup, s.rir FROM
          (SELECT id, performed_at FROM workout_sessions
           WHERE id NOT IN (SELECT session_id FROM local_watch_workouts WHERE state = 'running')
           ORDER BY julianday(performed_at) DESC LIMIT ?) w
        JOIN sets s ON s.session_id = w.id ORDER BY julianday(w.performed_at) DESC, s.position
        """, arguments: [snapshotSessions])
    let byEx = Dictionary(grouping: prior) { $0["exercise_id"] as String }
    let watchExercises = exercises.map { ex -> WatchExercise in
      let rows = byEx[ex.id] ?? []
      let at: String? = rows.first?["performed_at"]
      let last = rows.filter { ($0["performed_at"] as String) == at && !($0["is_warmup"] as Bool) }.map {
        LastSet(reps: Double($0["reps"] as Int), weightKg: $0["weight_kg"], rir: $0["rir"])
      }
      return WatchExercise(
        id: ex.id, name: ex.name, isDumbbell: ex.isDumbbell, incrementKg: ex.incrementKg, restSeconds: ex.restSeconds,
        lastSets: last, lastAt: at.flatMap(Timestamp.parse))
    }

    let byId = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var lastUsed: [String: Double] = [:]
    var lastUsedAt: [String: Date] = [:]
    // SQLite's bare column with MAX() comes from the row holding the max.
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT template_id, MAX(julianday(performed_at)) AS at, performed_at FROM workout_sessions
        WHERE template_id IS NOT NULL GROUP BY template_id
        """)
    {
      lastUsed[r["template_id"]] = r["at"]
      lastUsedAt[r["template_id"]] = (r["performed_at"] as String?).flatMap(Timestamp.parse)
    }
    // Last used first; never used after, oldest first (as Train lists them).
    let templates = try Readouts.templates(db, known: byId).filter { !$0.archived }.enumerated().sorted { a, b in
      switch (lastUsed[a.element.id], lastUsed[b.element.id]) {
      case (let x?, let y?) where x != y: return x > y
      case (.some, nil): return true
      case (nil, .some): return false
      default: return a.offset < b.offset
      }
    }.map { t in
      WatchTemplate(
        id: t.element.id, name: t.element.name,
        rows: t.element.items.map { WatchTemplateRow(exerciseId: $0.exercise.id, targetSets: $0.targetSets) },
        lastUsedAt: lastUsedAt[t.element.id])
    }

    let p = try Row.fetchOne(db, sql: "SELECT rest_after_last_set, show_rir, accent_color FROM profile LIMIT 1")
    return WatchGymSnapshot(
      templates: templates, exercises: watchExercises, showRir: p?["show_rir"] ?? false,
      restAfterLastSet: p?["rest_after_last_set"] ?? false,
      // The Watch is always dark: the default accent's dark shade.
      accent: Accent.normalizeHex(p?["accent_color"]) ?? Accent.defaultDark, madeAt: now)
  }

  // MARK: - A workout from the Watch

  /// `erasedAt`: when Delete all last ran on this phone (nil: never).
  public func applyWatchWorkout(_ w: WatchWorkout, erasedAt: Date? = nil, now: Date = Date()) throws -> WatchApplyResult {
    let userId = userId
    return try writer.write { db in
      if let erasedAt {
        let held =
          try Self.watchState(db, w.id) != nil
          || Row.fetchOne(db, sql: "SELECT 1 FROM workout_sessions WHERE id = ?", arguments: [w.id]) != nil
        if WatchGym.phoneRefusesAsErased(w, erasedAt: erasedAt, inDatabase: held) { return .erased }
      }
      return try Self.applyWatchWorkout(db, w, userId: userId, now: now)
    }
  }

  /// In one transaction: Delete is final on both sides; a refused value
  /// changes nothing; otherwise the Watch's copy merged with the phone's
  /// (per set by change time, `WatchGym.merge`, the phone the receiver),
  /// the sets saved as `saveSessionSets` saves them, the end at Done; Done
  /// with no set removes it. Nothing is written when the merge adds
  /// nothing (the same copy again, or an older one arriving late).
  static func applyWatchWorkout(_ db: Database, _ w: WatchWorkout, userId: String, now: Date) throws -> WatchApplyResult {
    let state = try String.fetchOne(db, sql: "SELECT state FROM local_watch_workouts WHERE session_id = ?", arguments: [w.id])
    if state == "deleted" {
      return w.deleted ? .applied : .merged(tombstone(w))
    }
    if w.deleted {
      try remove(db, w, now: now)
      return .applied
    }
    // Exercises made on the Watch: checked here, made only once nothing
    // refuses the workout (a refused one writes nothing).
    let (make, badExercise) = try exercisesToMake(db, w)
    if let badExercise { return .refused(badExercise) }
    let making = Set(make.map(\.id))
    if let reason = try refusal(db, SessionSets.toSetInputs(w.exerciseIds, w.rowsByEx), making: making) {
      return .refused(reason)
    }

    let mine = state == nil ? nil : try watchWorkout(db, id: w.id)
    let merged = mine.map { WatchGym.merge($0, w) } ?? w
    let reply: WatchApplyResult = WatchGym.sameContent(merged, w) ? .applied : .merged(merged)
    if let mine, WatchGym.sameContent(merged, mine) {
      try makeExercises(db, make, userId: userId, now: now)
      return reply
    }

    let inputs = SessionSets.toSetInputs(merged.exerciseIds, merged.rowsByEx)
    if let reason = try refusal(db, inputs, making: making) { return .refused(reason) }
    try makeExercises(db, make, userId: userId, now: now)
    if merged.isDone && inputs.isEmpty {
      try remove(db, merged, now: now)
      return reply
    }

    let at = Stored.iso(now)
    if try Row.fetchOne(db, sql: "SELECT 1 FROM workout_sessions WHERE id = ?", arguments: [w.id]) == nil {
      let template = try w.templateId.flatMap {
        try String.fetchOne(db, sql: "SELECT id FROM workout_templates WHERE id = ?", arguments: [$0])
      }
      try db.execute(
        sql: """
          INSERT INTO workout_sessions (id, user_id, template_id, performed_at, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, 0)
          """, arguments: [w.id, userId, template, Stored.iso(w.startedAt), at, at])
    }
    try db.execute(
      sql: "UPDATE workout_sessions SET exercise_ids = ?, updated_at = ? WHERE id = ?",
      arguments: [try jsonText(merged.exerciseIds), at, w.id])
    try replaceSets(
      db, userId: userId, sessionId: w.id, sets: inputs, finishedAt: merged.finishedAt.map(Stored.iso), now: now)

    try db.execute(
      sql: """
        INSERT OR REPLACE INTO local_watch_workouts
          (session_id, state, started_at, exercises_changed_at, finished_at, done_changed_at, applied_at, phone_changed)
        VALUES (?, ?, ?, ?, ?, ?, ?, 0)
        """,
      arguments: [
        w.id, merged.isDone ? "done" : "running", t(merged.startedAt), t(merged.exercisesChangedAt),
        merged.finishedAt.map(t), merged.doneChangedAt.map(t), t(now),
      ])
    // Each mark keeps when a Watch copy last changed its set (`applied_at`),
    // so a phone screen that hasn't taken that change in can't save over it.
    let oldApplied = Dictionary(
      try Row.fetchAll(db, sql: "SELECT set_id, applied_at FROM local_watch_sets WHERE session_id = ?", arguments: [w.id])
        .map { ($0["set_id"] as String, $0["applied_at"] as Double) }, uniquingKeysWith: { a, _ in a })
    let mineTimes = Dictionary((mine?.sets ?? []).map { ($0.id, $0.changedAt) }, uniquingKeysWith: { a, _ in a })
    func applied(_ id: String, _ same: Bool) -> Double { same ? oldApplied[id] ?? 0 : t(now) }
    try db.execute(sql: "DELETE FROM local_watch_sets WHERE session_id = ?", arguments: [w.id])
    for (i, s) in merged.sets.enumerated() {
      try mark(
        db, setId: s.id, sessionId: w.id, exerciseId: s.exerciseId, position: i, at: s.changedAt, removed: false,
        appliedAt: applied(s.id, mineTimes[s.id] == s.changedAt))
    }
    for (id, removedAt) in merged.removed {
      try mark(
        db, setId: id, sessionId: w.id, exerciseId: "", position: -1, at: removedAt, removed: true,
        appliedAt: applied(id, mine?.removed[id] == removedAt))
    }
    return reply
  }

  /// Deleted (or Done with no set): its sets and session go, and the row
  /// stays as deleted, so Delete is final.
  private static func remove(_ db: Database, _ w: WatchWorkout, now: Date) throws {
    try db.execute(sql: "DELETE FROM sets WHERE session_id = ?", arguments: [w.id])
    try db.execute(sql: "DELETE FROM workout_sessions WHERE id = ?", arguments: [w.id])
    try db.execute(sql: "DELETE FROM local_watch_sets WHERE session_id = ?", arguments: [w.id])
    try db.execute(
      sql: """
        INSERT OR REPLACE INTO local_watch_workouts
          (session_id, state, started_at, exercises_changed_at, finished_at, done_changed_at, applied_at, phone_changed)
        VALUES (?, 'deleted', ?, ?, ?, ?, ?, 0)
        """,
      arguments: [w.id, t(w.startedAt), t(w.exercisesChangedAt), w.finishedAt.map(t), w.doneChangedAt.map(t), t(now)])
  }

  /// The copy that tells the other side a workout was deleted.
  static func tombstone(_ w: WatchWorkout) -> WatchWorkout {
    WatchWorkout(
      id: w.id, templateId: w.templateId, startedAt: w.startedAt, exerciseIds: w.exerciseIds,
      exercisesChangedAt: w.exercisesChangedAt, sets: w.sets, removed: w.removed, finishedAt: w.finishedAt,
      doneChangedAt: w.doneChangedAt, deleted: true)
  }

  /// `appliedAt`: when a Watch copy changed it; 0 for a phone change.
  static func mark(
    _ db: Database, setId: String, sessionId: String, exerciseId: String, position: Int, at: Date, removed: Bool,
    appliedAt: Double = 0
  ) throws {
    try db.execute(
      sql: """
        INSERT INTO local_watch_sets (set_id, session_id, exercise_id, position, changed_at, removed, applied_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT (set_id) DO UPDATE SET exercise_id = excluded.exercise_id, position = excluded.position,
          changed_at = excluded.changed_at, removed = excluded.removed, applied_at = excluded.applied_at
        """, arguments: [setId, sessionId, exerciseId, position, t(at), removed, appliedAt])
  }

  // MARK: - The phone's copy

  /// A Watch workout as the phone holds it, for sending; nil when the
  /// workout didn't come from the Watch.
  public func watchWorkout(id: String) throws -> WatchWorkout? {
    try writer.read { db in try Self.watchWorkout(db, id: id) }
  }

  static func watchWorkout(_ db: Database, id: String) throws -> WatchWorkout? {
    guard let w = try Row.fetchOne(db, sql: "SELECT * FROM local_watch_workouts WHERE session_id = ?", arguments: [id])
    else { return nil }
    let session = try Row.fetchOne(db, sql: "SELECT template_id, exercise_ids FROM workout_sessions WHERE id = ?", arguments: [id])
    let marks = try Row.fetchAll(
      db, sql: "SELECT * FROM local_watch_sets WHERE session_id = ? ORDER BY position, set_id", arguments: [id])
    let saved = try Row.fetchAll(db, sql: "SELECT * FROM sets WHERE session_id = ? ORDER BY position", arguments: [id])
    var changed: [String: Date] = [:]
    var removed: [String: Date] = [:]
    for m in marks {
      if m["removed"] as Bool { removed[m["set_id"]] = date(m["changed_at"]) } else { changed[m["set_id"]] = date(m["changed_at"]) }
    }
    // Saved sets first (as positioned), then the Watch's empty rows; the
    // Watch keeps its own order when it merges this copy.
    let savedIds = Set(saved.map { $0["id"] as String })
    var sets = saved.map { r in
      WatchSet(
        exerciseId: r["exercise_id"],
        row: SetRow(
          reps: String(r["reps"] as Int), kg: r["weight_kg"], isWarmup: r["is_warmup"],
          rir: (r["rir"] as Int?).map(String.init) ?? "", done: true, doneAt: r["done_at"], id: r["id"]),
        changedAt: changed[r["id"]] ?? date(0))
    }
    // Only a saved set (one with numbers) brings its exercise back to the
    // list: an empty row of an exercise the phone removed stays out, or
    // the removal wouldn't stick (as `WatchGym.merge` rules).
    var ids = Readouts.list(session?["exercise_ids"]) ?? []
    for s in sets where !ids.contains(s.exerciseId) { ids.append(s.exerciseId) }
    for m in marks where !(m["removed"] as Bool) && !savedIds.contains(m["set_id"] as String)
      && ids.contains(m["exercise_id"] as String)
    {
      sets.append(WatchSet(exerciseId: m["exercise_id"], row: SetRow(id: m["set_id"]), changedAt: date(m["changed_at"])))
    }
    let deleted = (w["state"] as String) == "deleted"
    return WatchWorkout(
      id: id, templateId: session?["template_id"], startedAt: date(w["started_at"]), exerciseIds: deleted ? [] : ids,
      exercisesChangedAt: date(w["exercises_changed_at"]), sets: deleted ? [] : sets, removed: deleted ? [:] : removed,
      finishedAt: (w["finished_at"] as Double?).map(date), doneChangedAt: (w["done_changed_at"] as Double?).map(date),
      deleted: deleted)
  }

  /// The Watch workouts a phone save changed since they were last sent.
  public func watchWorkoutsToSend() throws -> [WatchWorkout] {
    try writer.read { db in
      try String.fetchAll(db, sql: "SELECT session_id FROM local_watch_workouts WHERE phone_changed = 1 ORDER BY session_id")
        .compactMap { try Self.watchWorkout(db, id: $0) }
    }
  }

  /// Sent (queued with the system): cleared only while the copy is still
  /// the phone's, so a save made meanwhile is sent too.
  public func watchWorkoutsSent(_ copies: [WatchWorkout]) throws {
    try writer.write { db in
      for c in copies {
        guard let now = try Self.watchWorkout(db, id: c.id), WatchGym.sameContent(now, c) else { continue }
        try db.execute(sql: "UPDATE local_watch_workouts SET phone_changed = 0 WHERE session_id = ?", arguments: [c.id])
      }
    }
  }

  static func watchSessionState(_ db: Database, id: String) throws -> WatchSessionState? {
    guard let row = try Row.fetchOne(db, sql: "SELECT state, applied_at FROM local_watch_workouts WHERE session_id = ?", arguments: [id])
    else { return nil }
    var state = WatchSessionState(running: (row["state"] as String) == "running", appliedAt: row["applied_at"])
    let empty = try Row.fetchAll(
      db,
      sql: """
        SELECT set_id, exercise_id FROM local_watch_sets
        WHERE session_id = ? AND removed = 0 AND set_id NOT IN (SELECT id FROM sets WHERE session_id = ?)
        ORDER BY position, set_id
        """, arguments: [id, id])
    for r in empty { state.planned[r["exercise_id"], default: []].append(r["set_id"]) }
    return state
  }
}
