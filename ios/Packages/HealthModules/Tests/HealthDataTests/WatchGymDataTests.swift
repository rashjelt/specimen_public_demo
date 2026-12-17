// The phone's side of the Watch's gym workouts (docs/watch-gym-plan.md
// steps 1 and 2), on the Gym seed of TrainTests (`gym()`). Expected values
// are the "Hand-written cases" in docs/decisions.md 2026-11-25 "Watch link
// (wave 2, A)".
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

/// 2026-11-08T10:00:00Z, the morning after the seed's last workout.
private let start = Date(timeIntervalSince1970: 1_794_132_000)
private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

private func count(_ d: LocalDatabase, _ sql: String) throws -> Int { try d.writer.read { try Int.fetchOne($0, sql: sql) ?? 0 } }
private func sets(_ d: LocalDatabase, _ session: String = "ww") throws -> [String] {
  try d.writer.read {
    try Row.fetchAll($0, sql: "SELECT id, reps, weight_kg FROM sets WHERE session_id = ? ORDER BY position", arguments: [session])
      .map { "\($0["id"] as String) \($0["reps"] as Int)x\($0["weight_kg"] as Double)" }
  }
}

/// Full Body started on the Watch at `start`: bench 2 rows, row 3 rows,
/// bench's first set logged 8 x 67.5 at +5 min.
private func watchWorkout(_ d: LocalDatabase) throws -> WatchWorkout {
  let snap = try d.watchGymSnapshot(now: start)
  var w = WatchGym.start(id: "ww", template: snap.templates.first, snapshot: snap, at: start)
  w = try #require(log(w, "bench", 0, kg: 67.5, reps: 8, at: at(5)))
  return w
}

/// What a phone screen showed: these ids, the Watch change taken in at `takenAt`.
private func seen(_ ids: Set<String>, _ takenAt: Date) -> WatchSeen {
  WatchSeen(ids: ids, takenAt: takenAt.timeIntervalSinceReferenceDate)
}

private func log(_ w: WatchWorkout, _ ex: String, _ i: Int, kg: Double, reps: Int, at: Date) -> WatchWorkout? {
  WatchGym.logSet(w, SetPlace(exerciseId: ex, index: i), draft: SetDraft(kg: kg, reps: reps), hint: nil, showRir: false, at: at)
}

@Suite struct WatchGymDataTests {
  @Test func theSnapshotHasLastTimesSetsAndTemplates() throws {
    let d = try gym()
    let snap = try d.watchGymSnapshot(now: start)
    #expect(snap.templates.map(\.id) == ["t1"])
    #expect(snap.templates[0].rows == [WatchTemplateRow(exerciseId: "bench", targetSets: 2), WatchTemplateRow(exerciseId: "row", targetSets: 3)])
    // The newest of s1–s3 (1, 4 and 7 Nov), the one Start labels "last used".
    #expect(snap.templates[0].lastUsedAt == Timestamp.parse("2026-11-07T16:00:00+00:00"))
    #expect(snap.exercises.map(\.name) == ["Bench Press", "Curl", "Seated Row"])
    let bench = try #require(snap.exercise("bench"))
    #expect(bench.lastSets == [LastSet(reps: 8, weightKg: 65, rir: 2)])
    #expect(bench.lastAt == Timestamp.parse("2026-11-07T16:00:00+00:00"))
    #expect(bench.incrementKg == 2.5 && bench.restSeconds == 90)
    #expect(snap.exercise("curl")?.lastSets == [LastSet(reps: 12, weightKg: 10, rir: nil)])
    #expect(snap.exercise("row")?.lastSets == [])
    #expect(snap.accent == Accent.defaultDark)

    // A workout running on the Watch is never its own last time.
    _ = try d.applyWatchWorkout(try watchWorkout(d), now: at(6))
    #expect(try d.watchGymSnapshot(now: at(6)).exercise("bench")?.lastSets == [LastSet(reps: 8, weightKg: 65, rir: 2)])
  }

  @Test func aNewWorkoutIsAppliedAsReplaceSetsGivesIt() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    #expect(try d.applyWatchWorkout(w, now: at(6)) == .applied)
    #expect(try sets(d) == ["\(w.sets[0].id) 8x67.5"])
    let s = try #require(try d.writer.read { try Row.fetchOne($0, sql: "SELECT * FROM workout_sessions WHERE id = 'ww'") })
    #expect(Timestamp.parse(s["performed_at"]) == start)
    #expect(s["template_id"] as String? == "t1")
    #expect(Timestamp.parse(s["started_at"]) == at(5))
    #expect(Readouts.list(s["exercise_ids"]) == ["bench", "row"])
    // The unlogged rows aren't saved, but the phone's copy keeps them.
    let copy = try #require(try d.watchWorkout(id: "ww"))
    #expect(WatchGym.sameContent(copy, w))
    #expect(copy.sets.count == 5)
    let screen = try d.writer.read { try Readouts.session($0, id: "ww", now: at(6)) }
    #expect(screen?.watch?.running == true)
    #expect(screen?.watch?.appliedAt == at(6).timeIntervalSinceReferenceDate)
    // The Watch's empty rows by id, in its order, for the screen's planned rows (join).
    #expect(screen?.watch?.planned == ["bench": [w.sets[1].id], "row": w.sets[2...4].map(\.id)])
  }

  /// Found at the join: the phone's screen made new rows for a Watch
  /// workout's empty ones, so a set typed there sat beside the Watch's row.
  @Test func aSetTypedOnThePhoneFillsTheWatchsRow() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    _ = try d.applyWatchWorkout(w, now: at(6))
    let screen = try #require(try d.writer.read { try Readouts.session($0, id: "ww", now: at(6)) })
    let bench = try #require(screen.library.first { $0.id == "bench" })
    var rows = try #require(WatchGym.screenRows(saved: bench.existingRows, planned: screen.watch?.planned["bench"] ?? []))
    #expect(rows.map(\.id) == [w.sets[0].id, w.sets[1].id])
    rows[1].weight = "70"
    rows[1].reps = "6"
    let rowRows = (screen.watch?.planned["row"] ?? []).map { SetRow(id: $0) }
    try d.saveSessionSets(
      sessionId: "ww", sets: SessionSets.toSetInputs(["bench", "row"], ["bench": rows, "row": rowRows]),
      seen: seen(Set(w.sets.map(\.id)), at(6)), now: at(7))
    let copy = try #require(try d.watchWorkout(id: "ww"))
    // Still five rows: the phone's set is the Watch's second bench row.
    #expect(copy.sets.count == 5)
    let merged = WatchGym.merge(w, copy)
    #expect(merged.sets.count == 5)
    #expect(merged.rows("bench").map(\.reps) == ["8", "6"])
  }

  @Test func theSameCopyTwiceOrAnOlderOneLateChangesNothing() throws {
    let d = try gym()
    let first = try watchWorkout(d)
    let second = try #require(log(first, "bench", 1, kg: 70, reps: 6, at: at(8)))
    #expect(try d.applyWatchWorkout(second, now: at(9)) == .applied)
    let updated = try d.writer.read { try String.fetchOne($0, sql: "SELECT updated_at FROM workout_sessions WHERE id = 'ww'") }
    #expect(try d.applyWatchWorkout(second, now: at(10)) == .applied)
    // The older copy arrives late: the phone answers with its newer one.
    guard case .merged(let back) = try d.applyWatchWorkout(first, now: at(11)) else { Issue.record("not merged"); return }
    #expect(WatchGym.sameContent(back, second))
    #expect(try sets(d).count == 2)
    #expect(try d.writer.read { try String.fetchOne($0, sql: "SELECT updated_at FROM workout_sessions WHERE id = 'ww'") } == updated)
  }

  @Test func aPhoneEditAndAWatchSetMeanwhileBothStay() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    _ = try d.applyWatchWorkout(w, now: at(6))
    let a1 = w.sets[0].id
    // The phone's screen changes bench's first set to 70 kg at +7.
    let edited = SetInput(id: a1, exercise_id: "bench", position: 0, reps: 8, weight_kg: 70, is_warmup: false, rir: nil, done_at: w.sets[0].row.doneAt)
    try d.saveSessionSets(sessionId: "ww", sets: [edited], seen: seen([a1], at(6)), now: at(7))
    // Meanwhile the Watch logged bench's second set at +8, not knowing the edit.
    let watch = try #require(log(w, "bench", 1, kg: 67.5, reps: 7, at: at(8)))
    guard case .merged(let back) = try d.applyWatchWorkout(watch, now: at(9)) else { Issue.record("not merged"); return }
    #expect(try sets(d) == ["\(a1) 8x70.0", "\(w.sets[1].id) 7x67.5"])
    #expect(back.sets.first { $0.id == a1 }?.row.weight == "70")
  }

  @Test func aPhoneSaveStampsOnlyTheSetsItChangedAndKeepsUnseenOnes() throws {
    let d = try gym()
    var w = try watchWorkout(d)
    w = try #require(log(w, "row", 0, kg: 50, reps: 10, at: at(9)))
    _ = try d.applyWatchWorkout(w, now: at(10))
    #expect(try d.watchWorkoutsToSend().isEmpty)
    let (a1, r1) = (w.sets[0].id, w.sets[2].id)
    let copy = try #require(try d.watchWorkout(id: "ww"))
    // The phone screen opened with a1 only; the Watch's r1 came after.
    let inputs = SessionSets.toSetInputs(copy.exerciseIds, copy.rowsByEx).filter { $0.id == a1 }
    let changed = SetInput(
      id: a1, exercise_id: "bench", position: 0, reps: 9, weight_kg: 67.5, is_warmup: false, rir: nil, done_at: inputs[0].done_at)
    try d.saveSessionSets(sessionId: "ww", sets: [changed], seen: seen([a1], at(10)), now: at(12))
    #expect(try sets(d) == ["\(a1) 9x67.5", "\(r1) 10x50.0"])
    let after = try #require(try d.watchWorkout(id: "ww"))
    #expect(after.sets.first { $0.id == a1 }?.changedAt == at(12))
    #expect(after.sets.first { $0.id == r1 }?.changedAt == at(9))
    #expect(after.removed.isEmpty)
    // The link sends it, then clears the mark.
    let toSend = try d.watchWorkoutsToSend()
    #expect(toSend.map(\.id) == ["ww"])
    try d.watchWorkoutsSent(toSend)
    #expect(try d.watchWorkoutsToSend().isEmpty)
    // A set removed on the phone (seen) leaves a mark with its time.
    try d.saveSessionSets(sessionId: "ww", sets: [changed], seen: seen([a1, r1], at(10)), now: at(13))
    #expect(try d.watchWorkout(id: "ww")?.removed == [r1: at(13)])
  }

  @Test func aScreenThatHasntTakenInAWatchEditDoesntSaveOverIt() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    _ = try d.applyWatchWorkout(w, now: at(6))
    let a1 = w.sets[0]
    // The Watch changes a1 to 70 kg at +8 (applied +9); the screen took in +6 only.
    var edited = w
    edited.sets[0].row.weight = "70"
    edited.sets[0].changedAt = at(8)
    _ = try d.applyWatchWorkout(edited, now: at(9))
    let stale = SetInput(id: a1.id, exercise_id: "bench", position: 0, reps: 8, weight_kg: 67.5, is_warmup: false, rir: nil, done_at: a1.row.doneAt)
    try d.saveSessionSets(sessionId: "ww", sets: [stale], seen: seen([a1.id], at(6)), now: at(10))
    #expect(try sets(d) == ["\(a1.id) 8x70.0"])
    #expect(try d.watchWorkoutsToSend().isEmpty)
    // Taken in (+9): the screen's change now counts.
    try d.saveSessionSets(sessionId: "ww", sets: [stale], seen: seen([a1.id], at(9)), now: at(11))
    #expect(try sets(d) == ["\(a1.id) 8x67.5"])
    // Un-ticked on the Watch at +12 (applied +13): a stale screen doesn't bring it back.
    let back = try #require(try d.watchWorkout(id: "ww"))
    let (unticked, _) = try #require(WatchGym.untick(back, SetPlace(exerciseId: "bench", index: 0), at: at(12)))
    _ = try d.applyWatchWorkout(unticked, now: at(13))
    try d.saveSessionSets(sessionId: "ww", sets: [stale], seen: seen([a1.id], at(9)), now: at(14))
    #expect(try sets(d) == [])
  }

  @Test func aStaleSaveKeepsTheWatchsSetInItsPlace() throws {
    let d = try gym()
    let w = try #require(log(try watchWorkout(d), "bench", 1, kg: 70, reps: 5, at: at(6)))
    _ = try d.applyWatchWorkout(w, now: at(7))
    let bench = w.sets.filter { $0.exerciseId == "bench" }.map(\.id)
    // The Watch changes the first set to 72,5 kg at +8 (applied +9); the screen took in +7.
    var edited = w
    edited.sets[0].row.weight = "72,5"
    edited.sets[0].changedAt = at(8)
    _ = try d.applyWatchWorkout(edited, now: at(9))
    let stale = [
      SetInput(id: bench[0], exercise_id: "bench", position: 0, reps: 8, weight_kg: 67.5, is_warmup: false, rir: nil, done_at: nil),
      SetInput(id: bench[1], exercise_id: "bench", position: 1, reps: 5, weight_kg: 70, is_warmup: false, rir: nil, done_at: nil),
    ]
    try d.saveSessionSets(sessionId: "ww", sets: stale, seen: seen(Set(bench), at(7)), now: at(10))
    #expect(try sets(d) == ["\(bench[0]) 8x72.5", "\(bench[1]) 5x70.0"])
  }

  @Test func anExerciseRemovedOnThePhoneStaysRemoved() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    _ = try d.applyWatchWorkout(w, now: at(6))
    // The phone takes Seated Row (only empty Watch rows) out at +7.
    try d.setSessionExercises(sessionId: "ww", exerciseIds: ["bench"], now: at(7))
    let copy = try #require(try d.watchWorkout(id: "ww"))
    #expect(copy.exerciseIds == ["bench"])
    #expect(!copy.sets.contains { $0.exerciseId == "row" })
    // The Watch, not knowing, logs bench's second set at +8.
    let later = try #require(log(w, "bench", 1, kg: 70, reps: 5, at: at(8)))
    _ = try d.applyWatchWorkout(later, now: at(9))
    #expect(try d.watchWorkout(id: "ww")?.exerciseIds == ["bench"])
    #expect(WatchGym.takePhoneCopy(mine: later, phone: try #require(try d.watchWorkout(id: "ww"))).workout.exerciseIds == ["bench"])
  }

  @Test func doneSetsTheEndAndAnEmptyDoneRemovesIt() throws {
    let d = try gym()
    let done = WatchGym.finish(try watchWorkout(d), at: at(40))
    #expect(try d.applyWatchWorkout(done, now: at(41)) == .applied)
    let end = try d.writer.read { try String.fetchOne($0, sql: "SELECT finished_at FROM workout_sessions WHERE id = 'ww'") }
    #expect(end.flatMap(Timestamp.parse) == at(40))
    #expect(try d.watchGymSnapshot(now: at(41)).exercise("bench")?.lastSets == [LastSet(reps: 8, weightKg: 67.5, rir: nil)])

    let snap = try d.watchGymSnapshot(now: start)
    let running = WatchGym.start(id: "we", template: snap.templates.first, snapshot: snap, at: start)
    _ = try d.applyWatchWorkout(running, now: at(1))
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'we'") == 1)
    #expect(try d.applyWatchWorkout(WatchGym.finish(running, at: at(3)), now: at(4)) == .applied)
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'we'") == 0)
  }

  @Test func aBadValueIsRefusedAndNothingChanges() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    _ = try d.applyWatchWorkout(w, now: at(6))
    var bad = w
    bad.sets[1].row = SetRow(reps: "1001", weight: "60", done: true, id: bad.sets[1].id)
    bad.sets[1].changedAt = at(8)
    #expect(try d.applyWatchWorkout(bad, now: at(9)) == .refused("a set's numbers are out of range."))
    // An exercise deleted on the phone.
    var gone = w
    gone.exerciseIds.append("deleted")
    gone.sets.append(WatchSet(exerciseId: "deleted", row: SetRow(reps: "5", weight: "20", done: true, id: "x1"), changedAt: at(8)))
    #expect(try d.applyWatchWorkout(gone, now: at(9)) == .refused("an exercise in it was deleted on the iPhone."))
    #expect(try sets(d) == ["\(w.sets[0].id) 8x67.5"])
    #expect(WatchGym.sameContent(try #require(try d.watchWorkout(id: "ww")), w))
    // Refused before anything was saved: no workout.
    var fresh = bad
    fresh = WatchWorkout(id: "wf", templateId: nil, startedAt: start, exerciseIds: fresh.exerciseIds, exercisesChangedAt: start, sets: fresh.sets)
    #expect(try d.applyWatchWorkout(fresh, now: at(9)) == .refused("a set's numbers are out of range."))
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'wf'") == 0)
    #expect(try count(d, "SELECT COUNT(*) FROM local_watch_workouts WHERE session_id = 'wf'") == 0)
    // RIR out of range: the acronym keeps its capitals after the Watch's colon.
    var rir = w
    rir.sets[1].row = SetRow(reps: "5", weight: "60", rir: "9", done: true, id: rir.sets[1].id)
    rir.sets[1].changedAt = at(8)
    #expect(try d.applyWatchWorkout(rir, now: at(9)) == .refused("RIR must be between 0 and 5."))
  }

  @Test func deleteIsFinalOnBothSides() throws {
    let d = try gym()
    let w = try watchWorkout(d)
    _ = try d.applyWatchWorkout(w, now: at(6))
    // Deleted on the phone: the Watch is told, and a later copy can't bring it back.
    try d.deleteSession(id: "ww", now: at(7))
    #expect(try d.watchWorkoutsToSend().map(\.deleted) == [true])
    let later = try #require(log(w, "bench", 1, kg: 70, reps: 5, at: at(8)))
    guard case .merged(let back) = try d.applyWatchWorkout(later, now: at(9)) else { Issue.record("not merged"); return }
    #expect(back.deleted)
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'ww'") == 0)

    // Deleted on the Watch (a refused one, 11a, or the running one).
    let other = WatchWorkout(id: "w2", templateId: nil, startedAt: start, exerciseIds: w.exerciseIds, exercisesChangedAt: start, sets: w.sets)
    _ = try d.applyWatchWorkout(other, now: at(10))
    var deleted = other
    deleted.deleted = true
    #expect(try d.applyWatchWorkout(deleted, now: at(11)) == .applied)
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'w2'") == 0)
    #expect(try d.applyWatchWorkout(other, now: at(12)) == .merged(LocalDatabase.tombstone(other)))
  }

  @Test func anEmptyRunningWatchWorkoutIsNotCleanedAway() throws {
    let d = try gym()
    let snap = try d.watchGymSnapshot(now: start)
    _ = try d.applyWatchWorkout(WatchGym.start(id: "we", template: nil, snapshot: snap, at: start), now: at(1))
    try d.deleteEmptySessions(startedBefore: at(60), now: at(60))
    #expect(try count(d, "SELECT COUNT(*) FROM workout_sessions WHERE id = 'we'") == 1)
  }

  // MARK: - An empty Watch row removed on the phone (decisions.md 2026-11-25 "Watch fixes: the empty row")

  /// Bench a1 logged 8 x 65 at +5, a2 and a3 empty (a3 added with + Set at
  /// +5), applied at +6; the phone's screen opened then (takenAt +6) with
  /// bench's three rows and Seated Row's three.
  private func emptyRows(_ d: LocalDatabase) throws -> (w: WatchWorkout, bench: [String], row: [String]) {
    let snap = try d.watchGymSnapshot(now: start)
    var w = WatchGym.start(id: "ww", template: snap.templates.first, snapshot: snap, at: start)
    w = try #require(log(w, "bench", 0, kg: 65, reps: 8, at: at(5)))
    w = WatchGym.addSet(w, "bench", at: at(5))
    _ = try d.applyWatchWorkout(w, now: at(6))
    let screen = try #require(try d.writer.read { try Readouts.session($0, id: "ww", now: at(6)) })
    let bench = try #require(screen.library.first { $0.id == "bench" })
    let rows = try #require(WatchGym.screenRows(saved: bench.existingRows, planned: screen.watch?.planned["bench"] ?? []))
    return (w, rows.map(\.id), screen.watch?.planned["row"] ?? [])
  }

  /// The screen's save with bench's rows `bench` (a1 as logged) and row's empty ones.
  private func save(_ d: LocalDatabase, _ w: WatchWorkout, bench: [String], row: [String], shown: [String], now: Date) throws {
    let a1 = w.sets[0]
    let sets = [SetInput(id: a1.id, exercise_id: "bench", position: 0, reps: 8, weight_kg: 65, is_warmup: false, rir: nil, done_at: a1.row.doneAt)]
      .filter { bench.contains($0.id) }
    try d.saveSessionSets(
      sessionId: "ww", sets: sets,
      seen: WatchSeen(ids: Set(shown), takenAt: at(6).timeIntervalSinceReferenceDate, onScreen: Set(bench + row)), now: now)
  }

  private func removedMark(_ d: LocalDatabase, _ id: String) throws -> Bool? {
    try d.writer.read { try Bool.fetchOne($0, sql: "SELECT removed FROM local_watch_sets WHERE set_id = ?", arguments: [id]) }
  }

  @Test func anEmptyWatchRowRemovedOnThePhoneStaysRemoved() throws {
    let d = try gym()
    let (w, bench, row) = try emptyRows(d)
    #expect(bench.count == 3)
    try save(d, w, bench: Array(bench[0...1]), row: row, shown: bench + row, now: at(7))
    #expect(try removedMark(d, bench[2]) == true)
    let copy = try #require(try d.watchWorkout(id: "ww"))
    #expect(copy.removed == [bench[2]: at(7)])
    #expect(WatchGym.merge(w, copy).rows("bench").map(\.id) == Array(bench[0...1]))
    // The Watch logs a2 at +8, still holding a3: a3 stays removed.
    let later = try #require(log(w, "bench", 1, kg: 65, reps: 7, at: at(8)))
    guard case .merged(let back) = try d.applyWatchWorkout(later, now: at(9)) else { Issue.record("not merged"); return }
    #expect(back.rows("bench").map(\.id) == Array(bench[0...1]))
  }

  @Test func anEmptyRowTheWatchLoggedMeanwhileIsKept() throws {
    let d = try gym()
    let (w, bench, row) = try emptyRows(d)
    // The Watch logs a3 7 x 65 at +8 (applied +9), after the screen's +6.
    let logged = try #require(log(w, "bench", 2, kg: 65, reps: 7, at: at(8)))
    _ = try d.applyWatchWorkout(logged, now: at(9))
    try save(d, w, bench: Array(bench[0...1]), row: row, shown: bench + row, now: at(10))
    #expect(try removedMark(d, bench[2]) == false)
    #expect(try sets(d) == ["\(bench[0]) 8x65.0", "\(bench[2]) 7x65.0"])
  }

  @Test func anEmptyRowTheScreenNeverShowedIsNotRemoved() throws {
    let d = try gym()
    let (w, bench, row) = try emptyRows(d)
    try save(d, w, bench: Array(bench[0...1]), row: row, shown: Array(bench[0...1]) + row, now: at(7))
    #expect(try removedMark(d, bench[2]) == false)
    #expect(try d.watchWorkout(id: "ww")?.removed.isEmpty == true)
  }

  @Test func aSaveThatFailsLeavesNoRemovalMark() throws {
    let d = try gym()
    let (w, bench, row) = try emptyRows(d)
    // A failure inside the save's transaction (checkSets runs before it opens).
    try d.writer.write { try $0.execute(sql: "CREATE TRIGGER fail BEFORE INSERT ON sets BEGIN SELECT RAISE(ABORT, 'test'); END") }
    #expect(throws: (any Error).self) {
      try save(d, w, bench: Array(bench[0...1]), row: row, shown: bench + row, now: at(7))
    }
    #expect(try removedMark(d, bench[2]) == false)
    #expect(try d.watchWorkoutsToSend().isEmpty)
  }

  @Test func aLoggedRowRemovedWithTheScreensRowsIsStillRemoved() throws {
    let d = try gym()
    let (w, bench, row) = try emptyRows(d)
    try save(d, w, bench: Array(bench[1...2]), row: row, shown: bench + row, now: at(7))
    #expect(try sets(d) == [])
    #expect(try d.watchWorkout(id: "ww")?.removed == [bench[0]: at(7)])
  }

  @Test func otherWorkoutsSavesLeaveNoMarks() throws {
    let d = try gym()
    try d.saveSessionSets(
      sessionId: "s3",
      sets: [SetInput(id: "c1", exercise_id: "bench", position: 0, reps: 9, weight_kg: 65, is_warmup: false, rir: 2, done_at: nil)],
      seen: seen([], start), now: start)
    #expect(try count(d, "SELECT COUNT(*) FROM local_watch_sets") == 0)
    #expect(try count(d, "SELECT COUNT(*) FROM local_watch_workouts") == 0)
  }
}
