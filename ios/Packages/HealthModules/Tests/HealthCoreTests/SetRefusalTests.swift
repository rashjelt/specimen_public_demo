// A set the phone can't save (docs/audit-save-failures-plan.md step 1,
// answer 1a): which box is refused and why. Expected values are the ranges
// by hand (reps 0 to 1 000, kg 0 to 2 000, RIR 0 to 5) at their edges.
import Foundation
import Testing

@testable import HealthCore

private let nbsp = "\u{a0}"

private func input(reps: Int = 8, kg: Double = 60, rir: Int? = 2) -> SetInput {
  SetInput(id: "s", exercise_id: "bench", position: 0, reps: reps, weight_kg: kg, is_warmup: false, rir: rir, done_at: nil)
}

@Suite struct SetRefusalTests {
  @Test func theEdgesAreSavedOnePastThemIsRefused() {
    #expect(SessionSets.refusal(input(rir: 5)) == nil)
    #expect(SessionSets.refusal(input(rir: 0)) == nil)
    #expect(SessionSets.refusal(input(rir: nil)) == nil)
    #expect(SessionSets.refusal(input(rir: 6)) == SetRefusal(field: .rir, message: "RIR must be between 0 and 5"))
    #expect(SessionSets.refusal(input(reps: 1000)) == nil)
    #expect(SessionSets.refusal(input(reps: 1001)) == SetRefusal(field: .reps, message: "Reps must be between 0 and 1\(nbsp)000"))
    #expect(SessionSets.refusal(input(kg: 2000)) == nil)
    #expect(SessionSets.refusal(input(kg: 2000.01)) == SetRefusal(field: .kg, message: "Weight must be between 0 and 2\(nbsp)000 kg"))
    #expect(SessionSets.refusal(input(reps: 0, kg: 0, rir: 0)) == nil)
  }

  @Test func theRowsRefusedAreFoundByIdAsTyped() {
    let rows = [
      SetRow(reps: "8", weight: "225", id: "a"),
      SetRow(reps: "8", weight: "2250", id: "b"),
      SetRow(reps: "", weight: "", rir: "9", id: "c"),  // no numbers: never saved, never refused
      SetRow(reps: "5", weight: "60", rir: "6", id: "d"),
    ]
    let refused = SessionSets.refusals(["bench"], ["bench": rows])
    #expect(refused.keys.sorted() == ["b", "d"])
    #expect(refused["b"]?.field == .kg)
    #expect(refused["d"]?.field == .rir)
  }

  @Test func aSaveNamesTheRefusedRowsAndLeaveWithoutItDropsThem() {
    let rows = [SetRow(reps: "8", weight: "60", id: "a"), SetRow(reps: "8", weight: "2250", id: "b")]
    let kept = SessionSets.toSave(["bench"], ["bench": rows], dropRefused: false)
    #expect(kept.sets.map(\.id) == ["a", "b"] && kept.refused == ["b"])
    let dropped = SessionSets.toSave(["bench"], ["bench": rows], dropRefused: true)
    #expect(dropped.sets.map(\.id) == ["a"] && dropped.refused.isEmpty)
  }

  // A failed save first: after Leave without it failed, the next question
  // says so, and Leave without it then closes (the user has been told).
  @Test func leavingAsksForAFailedSaveFirstThenARefusedSetElseNothing() {
    let names = ["bench": "Bench Press"]
    let bad = ["bench": [SetRow(reps: "5", weight: "60", rir: "6", id: "c")]]
    let good = ["bench": [SetRow(reps: "5", weight: "60", id: "c")]]
    #expect(
      SessionSets.leaveQuestion(["bench"], bad, names: names, unsaved: "Couldn't keep the sets on this phone: disk full")
        == LeaveQuestion(title: "The last change isn't saved", reason: "Couldn't keep the sets on this phone: disk full"))
    #expect(
      SessionSets.leaveQuestion(["bench"], bad, names: names, unsaved: nil)
        == LeaveQuestion(title: "A set isn't saved", reason: "Bench Press, set 1: RIR must be between 0 and 5."))
    #expect(
      SessionSets.leaveQuestion(["bench"], good, names: names, unsaved: "Couldn't keep the sets on this phone: disk full")
        == LeaveQuestion(title: "The last change isn't saved", reason: "Couldn't keep the sets on this phone: disk full"))
    #expect(SessionSets.leaveQuestion(["bench"], good, names: names, unsaved: nil) == nil)
  }

  @Test func theLineUnderTheSetsAndTheDialogsReasonNameTheSet() {
    let rows = [SetRow(reps: "8", weight: "60", id: "a"), SetRow(), SetRow(reps: "5", weight: "60", rir: "6", id: "c")]
    let refused = SessionSets.refusals(["bench"], ["bench": rows])
    #expect(SessionSets.refusedLines(rows, refused) == ["Set 3 isn't saved: RIR must be between 0 and 5."])
    #expect(
      SessionSets.refusedReasons(["bench"], ["bench": rows], refused, names: ["bench": "Bench Press"])
        == ["Bench Press, set 3: RIR must be between 0 and 5."])
  }
}
