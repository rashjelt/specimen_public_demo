// A workout's end and Done (the 2026-12-08 bug: a finished workout of today,
// opened later and left with Done, took the time of Done as its end).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z

private func set(_ id: String, _ pos: Int, done: String? = nil) -> SetInput {
  SetInput(id: id, exercise_id: "bench", position: pos, reps: 8, weight_kg: 65, is_warmup: false, rir: 2, done_at: done)
}

private func end(_ database: LocalDatabase) throws -> String? {
  try database.writer.read { try String.fetchOne($0, sql: "SELECT finished_at FROM workout_sessions WHERE id = 's3'") }
}

@Suite struct WorkoutEndTests {
  /// Added by hand without ✓ times (as one copied from another app), then
  /// opened on the phone and left with Done hours later.
  @Test func doneOnAWorkoutWithAnEndAndNoTicksKeepsItsEnd() throws {
    let database = try gym()
    try database.saveSessionSets(sessionId: "s3", sets: [set("c1", 0)], finishedAt: "2026-11-07T17:00:00.000Z", now: now)
    try database.saveSessionSets(sessionId: "s3", sets: [set("c1", 0)], finishedAt: "2026-11-07T21:20:00.000Z", now: now)
    #expect(try end(database) == "2026-11-07T17:00:00.000Z")
  }

  /// Finished after its last ✓ (Done on the phone, or Finish on the Watch).
  @Test func doneOnAWorkoutFinishedAfterItsLastTickKeepsItsEnd() throws {
    let database = try gym()
    let ticked = [set("c1", 0, done: "2026-11-07T16:05:00.000Z")]
    try database.saveSessionSets(sessionId: "s3", sets: ticked, finishedAt: "2026-11-07T17:00:00.000Z", now: now)
    try database.saveSessionSets(sessionId: "s3", sets: ticked, finishedAt: "2026-11-07T21:20:00.000Z", now: now)
    #expect(try end(database) == "2026-11-07T17:00:00.000Z")
  }

  /// No end yet: Done sets it.
  @Test func doneOnAWorkoutWithoutAnEndSetsIt() throws {
    let database = try gym()
    try database.saveSessionSets(sessionId: "s3", sets: [set("c1", 0)], finishedAt: "2026-11-07T16:30:00.000Z", now: now)
    #expect(try end(database) == "2026-11-07T16:30:00.000Z")
  }

  /// Trained now: the end follows the last ✓ until Done, which still sets
  /// it, also after a set ticked past an earlier Done.
  @Test func doneAfterASetTickedPastAnEarlierDoneSetsTheEnd() throws {
    let database = try gym()
    try database.saveSessionSets(
      sessionId: "s3", sets: [set("c1", 0, done: "2026-11-07T16:05:00.000Z")], finishedAt: "2026-11-07T16:10:00.000Z", now: now)
    let more = [set("c1", 0, done: "2026-11-07T16:05:00.000Z"), set("n1", 1, done: "2026-11-07T16:20:00.000Z")]
    try database.saveSessionSets(sessionId: "s3", sets: more, now: now)
    #expect(try end(database) == "2026-11-07T16:20:00.000Z")
    try database.saveSessionSets(sessionId: "s3", sets: more, finishedAt: "2026-11-07T16:22:00.000Z", now: now)
    #expect(try end(database) == "2026-11-07T16:22:00.000Z")
  }

  /// Still running on the Watch: Done always reaches it, even when the only
  /// ✓ was undone first and the stored end is later than every ✓ left.
  @Test func doneOnARunningWatchWorkoutReachesTheWatch() throws {
    let database = try gym()
    let start = Date(timeIntervalSince1970: 1_794_132_000)
    let snap = try database.watchGymSnapshot(now: start)
    var w = WatchGym.start(id: "ww", template: snap.templates.first, snapshot: snap, at: start)
    w = try #require(
      WatchGym.logSet(
        w, SetPlace(exerciseId: "bench", index: 0), draft: SetDraft(kg: 67.5, reps: 8), hint: nil, showRir: false,
        at: start.addingTimeInterval(300)))
    _ = try database.applyWatchWorkout(w, now: start.addingTimeInterval(360))
    let id = w.sets[0].id
    let undone = SetInput(id: id, exercise_id: "bench", position: 0, reps: 8, weight_kg: 67.5, is_warmup: false, rir: nil, done_at: nil)
    let seen = WatchSeen(ids: [id], takenAt: start.addingTimeInterval(360).timeIntervalSinceReferenceDate)
    try database.saveSessionSets(sessionId: "ww", sets: [undone], seen: seen, now: start.addingTimeInterval(420))
    try database.saveSessionSets(
      sessionId: "ww", sets: [undone], finishedAt: isoString(ms: epochMs(start.addingTimeInterval(480))), seen: seen,
      now: start.addingTimeInterval(480))
    #expect(try database.watchWorkout(id: "ww")?.isDone == true)
  }

  /// A Watch workout left open ends 1 s after its last change
  /// (`WatchGym.forgotten`); a phone Done later the same day keeps that end.
  /// An end equal to the last ✓ would be replaced (`isFinished`).
  @Test func aForgottenWatchWorkoutKeepsItsEndAfterAPhoneDone() throws {
    let database = try gym()
    let start = Date(timeIntervalSince1970: 1_794_132_000)
    let snap = try database.watchGymSnapshot(now: start)
    var w = WatchGym.start(id: "ww", template: snap.templates.first, snapshot: snap, at: start)
    let tick = start.addingTimeInterval(300)
    w = try #require(
      WatchGym.logSet(
        w, SetPlace(exerciseId: "bench", index: 0), draft: SetDraft(kg: 67.5, reps: 8), hint: nil, showRir: false, at: tick))
    let done = try #require(WatchGym.forgotten(w, now: start.addingTimeInterval(300 + 7200)))
    #expect(done == tick.addingTimeInterval(1))
    _ = try database.applyWatchWorkout(WatchGym.finish(w, at: done), now: start.addingTimeInterval(7600))
    let id = w.sets[0].id
    let ticked = SetInput(
      id: id, exercise_id: "bench", position: 0, reps: 8, weight_kg: 67.5, is_warmup: false, rir: nil, done_at: Timestamp.iso(tick))
    let seen = WatchSeen(ids: [id], takenAt: start.addingTimeInterval(7600).timeIntervalSinceReferenceDate)
    try database.saveSessionSets(
      sessionId: "ww", sets: [ticked], finishedAt: isoString(ms: epochMs(start.addingTimeInterval(9000))), seen: seen,
      now: start.addingTimeInterval(9000))
    let stored = try database.writer.read {
      try String.fetchOne($0, sql: "SELECT finished_at FROM workout_sessions WHERE id = 'ww'")
    }
    #expect(stored.flatMap(Timestamp.parse) == done)
  }
}
