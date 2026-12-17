// The Watch's kept workouts read back from its file
// (docs/audit-save-failures-plan.md step 5, finding 5): each workout on its
// own, so one that can't be decoded never takes the others with it, and the
// file is kept aside before the next save. The files are written by hand as
// the Watch writes them (JSONEncoder: dates as seconds since 2001, the key
// order free); 1_800_000_000 s since 1970 is 2027-01-15T08:00:00Z.
import Foundation
import Testing

@testable import HealthCore

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }

/// JSONEncoder's default: seconds since 2001-01-01 (978_307_200 s after 1970).
private func json(_ s: Double) -> String { String(format: "%.0f", 1_800_000_000 + s - 978_307_200) }

/// A finished workout as the Watch kept it before `newExercises` existed.
private let goodJSON = """
  {"id":"good","templateId":"tpl","startedAt":\(json(0)),"exerciseIds":["A"],"exercisesChangedAt":\(json(0)),
   "sets":[{"exerciseId":"A","changedAt":\(json(10)),
            "row":{"reps":"5","weight":"80","isWarmup":false,"rir":"","done":true,"doneAt":"2027-01-15T08:00:10Z","id":"a1"}}],
   "removed":{},"finishedAt":\(json(3600)),"deleted":false}
  """

private let good = WatchWorkout(
  id: "good", templateId: "tpl", startedAt: t(0), exerciseIds: ["A"], exercisesChangedAt: t(0),
  sets: [
    WatchSet(
      exerciseId: "A", row: SetRow(reps: "5", weight: "80", done: true, doneAt: "2027-01-15T08:00:10Z", id: "a1"),
      changedAt: t(10))
  ],
  finishedAt: t(3600))

/// A newer Watch's workout this one can't read: its start isn't a number.
private let badJSON = """
  {"id":"bad","templateId":null,"startedAt":"2027-01-15","exerciseIds":[],"exercisesChangedAt":\(json(0)),
   "sets":[],"removed":{},"deleted":false}
  """

private func data(_ s: String) -> Data { Data(s.utf8) }

@Suite struct WatchKeptTests {
  @Test func oneBadWorkoutLeavesTheGoodOneKept() {
    let file = data(
      """
      {"workout":\(badJSON),"unsent":[\(goodJSON),\(badJSON)],"pending":{"good":\(goodJSON),"bad":\(badJSON)},
       "sendStates":{"good":{"notSent":{}},"bad":{"refused":{"_0":"a set's numbers are out of range."}}}}
      """)
    let (kept, complete) = WatchKept.decode(file)
    #expect(!complete)
    #expect(kept.workout == nil)
    #expect(kept.unsent == [good])
    #expect(kept.pending == ["good": good])
    #expect(kept.sendStates == ["good": .notSent, "bad": .refused("a set's numbers are out of range.")])

    // The whole file goes aside before the next save; saves go on.
    let read = WatchKept.read(.success(file))
    #expect(read.kept == kept)
    #expect(read.aside == file)
    #expect(!read.blocked)
    #expect(read.unreadable)
  }

  @Test func aBadSendStateIsLeftOutAndTheFileKept() {
    let file = data(#"{"unsent":[\#(goodJSON)],"pending":{},"sendStates":{"good":{"lost":{}}}}"#)
    let (kept, complete) = WatchKept.decode(file)
    #expect(!complete)
    #expect(kept.unsent == [good])
    #expect(kept.sendStates == [:])
  }

  @Test func garbageIsEmptyAndKeptAside() {
    for bytes in [data("garbage"), Data(), data("[1, 2]"), data(#"{"unsent": 5}"#)] {
      let (kept, complete) = WatchKept.decode(bytes)
      #expect(kept == WatchKept())
      #expect(!complete)
      let read = WatchKept.read(.success(bytes))
      #expect(read.aside == bytes)
      #expect(!read.blocked)
    }
  }

  @Test func anOlderShapeReadsInFull() {
    // No running workout, no `newExercises` on the workout.
    let file = data(#"{"unsent":[\#(goodJSON)],"pending":{"good":\#(goodJSON)},"sendStates":{"good":{"sent":{}}}}"#)
    let (kept, complete) = WatchKept.decode(file)
    #expect(complete)
    #expect(kept == WatchKept(unsent: [good], pending: ["good": good], sendStates: ["good": .sent]))
    let read = WatchKept.read(.success(file))
    #expect(read.aside == nil)
    #expect(!read.unreadable)
    // A list missing altogether is empty, not unreadable.
    #expect(WatchKept.decode(data(#"{"unsent":[\#(goodJSON)]}"#)) == (WatchKept(unsent: [good]), true))
  }

  @Test func whatTheWatchWritesReadsBackWhole() throws {
    var running = good
    running.finishedAt = nil
    running.newExercises = [WatchNewExercise(id: "n1", name: "Cable fly", muscles: ExerciseMuscles(primary: "Chest", secondary: []), equipment: "Cable")]
    let kept = WatchKept(
      workout: running, unsent: [good], pending: ["good": good], sendStates: ["good": .refused("why"), "x": .notSent])
    let (back, complete) = WatchKept.decode(try WatchLinkPayload.encode(kept))
    #expect(complete)
    #expect(back == kept)
  }

  @Test func aMissingFileIsEmptyAndAnUnreadableOneStopsSaves() {
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent("no-such-\(UUID().uuidString).json")
    let none = WatchKept.read(Result { try Data(contentsOf: missing) })
    #expect(none == WatchKeptRead(kept: WatchKept(), aside: nil, blocked: false))
    #expect(!none.unreadable)

    // Locked before the first unlock, or a disk error: nothing is known, so
    // nothing may be written over it this run.
    let locked = WatchKept.read(.failure(CocoaError(.fileReadNoPermission)))
    #expect(locked == WatchKeptRead(kept: WatchKept(), aside: nil, blocked: true))
    #expect(locked.unreadable)
  }

  @Test func theAsideFileIsNamedByTheTimeAndNeverReused() {
    #expect(WatchKept.asideName(at: t(0), attempt: 0) == "workouts-unreadable-20270115T080000Z.json")
    #expect(WatchKept.asideName(at: t(0), attempt: 1) == "workouts-unreadable-20270115T080000Z-2.json")
  }
}
