// A phone save to a workout running on the Watch (docs/watch-gym-plan.md
// step 2), called inside TrainWrites' transactions: the Watch's changes the
// screen hasn't taken in are kept, and only what the phone changed is
// marked for sending. Split from WatchGymData.swift to keep both files
// short; the tables and times are described there.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// On a Watch workout the Watch's changes the screen hasn't taken in
  /// win over the screen's older rows: a set changed, un-ticked or removed
  /// by a Watch copy applied after `seen.takenAt` keeps the database's
  /// version in the screen's place (so its order holds), and a saved set
  /// the screen never showed is kept after the screen's.
  static func keepingWatchChanges(_ db: Database, sessionId: String, sets: [SetInput], seen: WatchSeen?) throws
    -> [SetInput]
  {
    guard let seen, try watchState(db, sessionId).map({ $0 != "deleted" }) == true else { return sets }
    let newer = try String.fetchSet(
      db, sql: "SELECT set_id FROM local_watch_sets WHERE session_id = ? AND applied_at > ?", arguments: [sessionId, seen.takenAt])
    let saved = try Row.fetchAll(db, sql: "SELECT * FROM sets WHERE session_id = ? ORDER BY position", arguments: [sessionId])
    func input(_ r: Row, at position: Int) -> SetInput {
      SetInput(
        id: r["id"], exercise_id: r["exercise_id"], position: position, reps: r["reps"], weight_kg: r["weight_kg"],
        is_warmup: r["is_warmup"], rir: r["rir"], done_at: r["done_at"])
    }
    let savedById = Dictionary(saved.map { ($0["id"] as String, $0) }, uniquingKeysWith: { a, _ in a })
    // Un-ticked or removed on the Watch: gone from the save.
    let mine = sets.compactMap { s in
      newer.contains(s.id) ? savedById[s.id].map { input($0, at: s.position) } : s
    }
    let ids = Set(sets.map(\.id))
    let end = (sets.map(\.position).max() ?? -1) + 1
    let kept = saved.filter { r in
      let id: String = r["id"]
      return !ids.contains(id) && (!seen.ids.contains(id) || newer.contains(id))
    }
    return mine + kept.enumerated().map { i, r in input(r, at: end + i) }
  }

  /// Stamps, in the save's transaction, only the sets whose values changed
  /// and the removed ones, and Done; the link then sends the workout.
  /// Other workouts' saves are unchanged.
  static func stampWatchSave(
    _ db: Database, sessionId: String, sets: [SetInput], finishedAt: String?, seen: WatchSeen?, now: Date
  ) throws {
    guard try watchState(db, sessionId).map({ $0 != "deleted" }) == true else { return }
    var old: [String: SetInput] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT * FROM sets WHERE session_id = ?", arguments: [sessionId]) {
      old[r["id"]] = SetInput(
        id: r["id"], exercise_id: r["exercise_id"], position: 0, reps: r["reps"], weight_kg: r["weight_kg"],
        is_warmup: r["is_warmup"], rir: r["rir"], done_at: r["done_at"])
    }
    var changed = false
    for s in sets {
      if let o = old[s.id], sameValues(o, s) { continue }
      try mark(db, setId: s.id, sessionId: sessionId, exerciseId: s.exercise_id, position: s.position, at: now, removed: false)
      changed = true
    }
    let kept = Set(sets.map(\.id))
    for (id, o) in old where !kept.contains(id) {
      try mark(db, setId: id, sessionId: sessionId, exerciseId: o.exercise_id, position: -1, at: now, removed: true)
      changed = true
    }
    // An empty Watch row the screen showed and no longer has: removed there.
    // One a Watch copy changed after the screen's last take-in stays (the
    // Watch may have logged it meanwhile), as `keepingWatchChanges` rules.
    if let seen, let onScreen = seen.onScreen {
      let empty = try Row.fetchAll(
        db,
        sql: "SELECT set_id, exercise_id FROM local_watch_sets WHERE session_id = ? AND removed = 0 AND applied_at <= ?",
        arguments: [sessionId, seen.takenAt])
      for r in empty {
        let id: String = r["set_id"]
        guard old[id] == nil, !kept.contains(id), seen.ids.contains(id), !onScreen.contains(id) else { continue }
        try mark(db, setId: id, sessionId: sessionId, exerciseId: r["exercise_id"], position: -1, at: now, removed: true)
        changed = true
      }
    }
    if let finishedAt, let end = Timestamp.parse(finishedAt) {
      try db.execute(
        sql: "UPDATE local_watch_workouts SET state = 'done', finished_at = ?, done_changed_at = ? WHERE session_id = ?",
        arguments: [t(end), t(now), sessionId])
      changed = true
    }
    if changed {
      try db.execute(sql: "UPDATE local_watch_workouts SET phone_changed = 1 WHERE session_id = ?", arguments: [sessionId])
    }
  }

  static func sameValues(_ a: SetInput, _ b: SetInput) -> Bool {
    a.exercise_id == b.exercise_id && a.reps == b.reps && a.weight_kg == b.weight_kg && a.is_warmup == b.is_warmup
      && a.rir == b.rir && a.done_at == b.done_at
  }

  /// A phone change to a Watch workout's exercise list.
  static func stampWatchList(_ db: Database, sessionId: String, now: Date) throws {
    try db.execute(
      sql: """
        UPDATE local_watch_workouts SET exercises_changed_at = ?, phone_changed = 1 WHERE session_id = ? AND state != 'deleted'
        """, arguments: [t(now), sessionId])
  }

  /// Delete on the phone: final on the Watch too.
  static func stampWatchDelete(_ db: Database, sessionId: String, now: Date) throws {
    guard try watchState(db, sessionId) != nil else { return }
    try db.execute(sql: "DELETE FROM local_watch_sets WHERE session_id = ?", arguments: [sessionId])
    try db.execute(
      sql: "UPDATE local_watch_workouts SET state = 'deleted', phone_changed = 1 WHERE session_id = ?", arguments: [sessionId])
  }

  static func watchState(_ db: Database, _ sessionId: String) throws -> String? {
    try String.fetchOne(db, sql: "SELECT state FROM local_watch_workouts WHERE session_id = ?", arguments: [sessionId])
  }
}
