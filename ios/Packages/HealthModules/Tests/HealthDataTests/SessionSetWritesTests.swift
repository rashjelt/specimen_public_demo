// One bad set no longer loses the workout (docs/audit-save-failures-plan.md
// step 1): a refused set keeps its stored version while the screen is open,
// a new one isn't saved, and the rest of the workout is. On the Gym seed of
// TrainTests (`gym()`): s3 has c1, bench 8 x 65.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z

private func set(_ id: String, _ pos: Int, reps: Int = 8, kg: Double, rir: Int? = 2) -> SetInput {
  SetInput(id: id, exercise_id: "bench", position: pos, reps: reps, weight_kg: kg, is_warmup: false, rir: rir, done_at: nil)
}

/// "id reps x kg @ position", in the workout's order.
private func rows(_ d: LocalDatabase, _ session: String = "s3") throws -> [String] {
  try d.writer.read {
    try Row.fetchAll($0, sql: "SELECT id, reps, weight_kg, position FROM sets WHERE session_id = ? ORDER BY position", arguments: [session])
      .map { "\($0["id"] as String) \($0["reps"] as Int)x\($0["weight_kg"] as Double) @\($0["position"] as Int)" }
  }
}

@Suite struct RefusedSetTests {
  @Test func aStoredSetThenRefusedStaysAsStoredAtItsNewPlace() throws {
    let d = try gym()
    try d.saveSessionSets(sessionId: "s3", sets: [set("n1", 0, kg: 225)], now: now)
    // A set typed above it and 2250 typed over its 225: the rest is saved.
    try d.saveSessionSets(sessionId: "s3", sets: [set("n0", 0, kg: 60), set("n1", 1, kg: 2250)], refused: ["n1"], now: now)
    #expect(try rows(d) == ["n0 8x60.0 @0", "n1 8x225.0 @1"])
  }

  @Test func aNewRefusedSetIsntSavedTheOthersAre() throws {
    let d = try gym()
    try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 70), set("x", 1, kg: 60, rir: 6)], refused: ["x"], now: now)
    #expect(try rows(d) == ["c1 8x70.0 @0"])
  }

  @Test func savingWithoutItDeletesItsStoredVersion() throws {
    let d = try gym()
    try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 65), set("n1", 1, kg: 225)], now: now)
    try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 65), set("n1", 1, kg: 2250)], refused: ["n1"], now: now)
    #expect(try rows(d) == ["c1 8x65.0 @0", "n1 8x225.0 @1"])
    // Leave without it: the screen saves once more without the row.
    try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 65)], now: now)
    #expect(try rows(d) == ["c1 8x65.0 @0"])
  }

  @Test func aSetOutOfRangeNotNamedRefusedStillThrows() throws {
    let d = try gym()
    #expect(throws: InputError.self) {
      try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 65), set("x", 1, kg: 2250)], refused: [], now: now)
    }
    #expect(try rows(d) == ["c1 8x65.0 @0"])
  }

  @Test func aDatabaseFailureLeavesTheSetsAsTheyWere() throws {
    let d = try gym()
    try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 65), set("n1", 1, kg: 225)], now: now)
    try d.writer.write { try $0.execute(sql: "CREATE TRIGGER fail BEFORE INSERT ON sets BEGIN SELECT RAISE(ABORT, 'disk full'); END") }
    #expect(throws: (any Error).self) {
      try d.saveSessionSets(
        sessionId: "s3", sets: [set("n0", 0, kg: 60), set("c1", 1, kg: 70), set("n1", 2, kg: 2250)], refused: ["n1"], now: now)
    }
    #expect(try rows(d) == ["c1 8x65.0 @0", "n1 8x225.0 @1"])
  }

  /// A Watch workout: the refused set goes in as stored before the Watch
  /// merge, so the phone doesn't tell the Watch it was removed.
  @Test func aWatchWorkoutsRefusedStoredSetIsntMarkedRemoved() throws {
    let d = try gym()
    let start = Date(timeIntervalSince1970: 1_794_132_000)
    let snap = try d.watchGymSnapshot(now: start)
    var w = WatchGym.start(id: "ww", template: snap.templates.first, snapshot: snap, at: start)
    w = try #require(
      WatchGym.logSet(
        w, SetPlace(exerciseId: "bench", index: 0), draft: SetDraft(kg: 67.5, reps: 8), hint: nil, showRir: false,
        at: start.addingTimeInterval(300)))
    _ = try d.applyWatchWorkout(w, now: start.addingTimeInterval(360))
    let a1 = w.sets[0]
    let typed = SetInput(
      id: a1.id, exercise_id: "bench", position: 0, reps: 8, weight_kg: 6750, is_warmup: false, rir: nil, done_at: a1.row.doneAt)
    try d.saveSessionSets(
      sessionId: "ww", sets: [typed], refused: [a1.id],
      seen: WatchSeen(ids: [a1.id], takenAt: start.addingTimeInterval(360).timeIntervalSinceReferenceDate),
      now: start.addingTimeInterval(420))
    #expect(try rows(d, "ww") == ["\(a1.id) 8x67.5 @0"])
    #expect(try d.watchWorkout(id: "ww")?.removed.isEmpty == true)
    #expect(try d.watchWorkoutsToSend().isEmpty)
  }
}

// Typed values saved as typed (docs/audit-save-failures-plan.md step 3): a
// set's weight shows rounded (22,56; 2026-12-08) with the saved kilos kept
// behind it, so saving the workout again keeps 22.555.
@Suite struct SetWeightAsTypedTests {
  @Test func a22555KgSetSurvivesAnotherSave() throws {
    let d = try gym()
    try d.saveSessionSets(sessionId: "s3", sets: [set("c1", 0, kg: 22.555)], now: now)
    // The workout screen's rows, saved again unchanged (each keystroke saves).
    let screen = try #require(try d.writer.read { try Readouts.session($0, id: "s3", now: now) })
    let byEx = Dictionary(uniqueKeysWithValues: screen.library.map { ($0.id, $0.existingRows) })
    #expect(byEx["bench"]?.map(\.weight) == ["22,56"])
    #expect(byEx["bench"]?.map(\.kg) == [22.555])
    try d.saveSessionSets(sessionId: "s3", sets: SessionSets.toSetInputs(screen.exerciseIds, byEx), now: now)
    #expect(try rows(d) == ["c1 8x22.555 @0"])
  }

  @Test func theWatchsCopyKeepsTheKilos() throws {
    let d = try gym()
    let start = Date(timeIntervalSince1970: 1_794_132_000)
    let snap = try d.watchGymSnapshot(now: start)
    var w = WatchGym.start(id: "ww", template: snap.templates.first, snapshot: snap, at: start)
    w = try #require(
      WatchGym.logSet(
        w, SetPlace(exerciseId: "bench", index: 0), draft: SetDraft(kg: 22.555, reps: 8), hint: nil, showRir: false,
        at: start.addingTimeInterval(300)))
    _ = try d.applyWatchWorkout(w, now: start.addingTimeInterval(360))
    #expect(try rows(d, "ww") == ["\(w.sets[0].id) 8x22.555 @0"])
    // The phone's copy back to the Watch, merged there: still 22.555.
    let copy = try #require(try d.watchWorkout(id: "ww"))
    #expect(copy.sets.first { $0.id == w.sets[0].id }?.row.weight == "22,56")
    #expect(copy.sets.first { $0.id == w.sets[0].id }?.row.kg == 22.555)
    #expect(WatchGym.merge(w, copy).sets[0].row.kg == 22.555)
  }
}
