// The Watch screens' rules moved out of the views at the join
// (docs/watch-gym-plan.md "How the work runs", Join). Expected values are
// the "Hand-written cases" in docs/decisions.md 2026-11-25 "Watch join
// (wave 3)".
import Foundation
import Testing

@testable import HealthCore

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }
private func done(_ id: String) -> WatchWorkout {
  WatchWorkout(id: id, templateId: nil, startedAt: t(0), exerciseIds: ["A"], exercisesChangedAt: t(0))
}

@Suite struct WatchGymScreenTests {
  @Test func logSetNeedsKgOrRepsAboveZero() {
    #expect(!WatchGym.canLog(SetDraft()))
    #expect(!WatchGym.canLog(SetDraft(kg: 0, reps: 0)))
    #expect(WatchGym.canLog(SetDraft(kg: 0, reps: 8)))
    #expect(WatchGym.canLog(SetDraft(kg: 20, reps: nil)))
    #expect(WatchGym.canLog(SetDraft(kg: 0.5, reps: 0)))
  }

  @Test func logSetRefusesARowLeftWithNoNumbers() throws {
    let w = WatchWorkout(
      id: "w", templateId: nil, startedAt: t(0), exerciseIds: ["A"], exercisesChangedAt: t(0),
      sets: [WatchSet(exerciseId: "A", row: SetRow(id: "a1"), changedAt: t(0))])
    let place = SetPlace(exerciseId: "A", index: 0)
    let last = LastSet(reps: 5, weightKg: 80)
    // 0 kg × 0 reps turned down from last time's: not logged, even with last time's numbers there.
    #expect(WatchGym.logSet(w, place, draft: SetDraft(kg: 0, reps: 0), hint: SetHint(last), showRir: false, at: t(60)) == nil)
    #expect(WatchGym.logSet(w, place, draft: SetDraft(kg: 0, reps: 0), hint: nil, showRir: false, at: t(60)) == nil)
    // Bodyweight: 0 kg × 8 logs.
    let bodyweight = try #require(
      WatchGym.logSet(w, place, draft: SetDraft(kg: 0, reps: 8), hint: nil, showRir: false, at: t(60)))
    #expect(bodyweight.sets[0].row.reps == "8")
    #expect(bodyweight.sets[0].row.done)
  }

  // Expected values: hand-written in docs/decisions.md 2026-11-28 "Watch: Skip set, the order, the crown".
  @Test func theCrownStepsEveryDetentTurned() {
    // The app's own detent, 0,34 of the free reading.
    #expect(WatchGym.crownDetent == 0.34)
    #expect(WatchGym.crownSteps(from: 0, to: 0.34) == 1)
    #expect(WatchGym.crownSteps(from: 0, to: 0.33) == 0)
    #expect(WatchGym.crownSteps(from: 0, to: -0.33) == 0)
    #expect(WatchGym.crownSteps(from: 0, to: 1) == 2)
    #expect(WatchGym.crownSteps(from: 1, to: 0) == -2)
    // The turn that gave 15 steps at 0,238 (a reading of 3,57): 10 now; 3,3 is 9.
    #expect(WatchGym.crownSteps(from: 0, to: 3.57) == 10)
    #expect(WatchGym.crownSteps(from: 0, to: 3.3) == 9)
    // From a reading already 2 steps on (0,68): to 1,02 is 1 step, back to 0,5 is 0.
    #expect(WatchGym.crownSteps(from: 0.68, to: 1.02) == 1)
    #expect(WatchGym.crownSteps(from: 0.68, to: 0.5) == 0)
    // Detents added up one at a time stay whole steps (0,1 + 0,2-style rounding).
    var at = 0.0
    for _ in 0..<300 { at += WatchGym.crownDetent }
    #expect(WatchGym.crownSteps(from: 0, to: at) == 300)
    #expect(WatchGym.crownSteps(from: at, to: 0) == -300)
  }

  // The same rule with a third of a unit as the detent (the brief's cases).
  @Test func theCrownStepsEveryThirdOfAUnit() {
    let third = 1.0 / 3.0
    #expect(WatchGym.crownSteps(from: 0, to: third, detent: third) == 1)
    #expect(WatchGym.crownSteps(from: 0, to: 1, detent: third) == 3)
    #expect(WatchGym.crownSteps(from: 1, to: 0, detent: third) == -3)
    #expect(WatchGym.crownSteps(from: 0, to: 0.3, detent: third) == 0)
    #expect(WatchGym.crownSteps(from: 0, to: -0.3, detent: third) == 0)
    #expect(WatchGym.crownSteps(from: 0, to: 0.5, detent: third) == 1)
    #expect(WatchGym.crownSteps(from: 0, to: -0.7, detent: third) == -2)
    #expect(WatchGym.crownSteps(from: 3, to: 1, detent: third) == -6)
  }

  @Test func theRestScreenTapsOnlyAsTheTimeRunsOut() {
    #expect(WatchGym.restScreenTaps(end: t(0), now: t(0)))
    #expect(WatchGym.restScreenTaps(end: t(0), now: t(1.9)))
    #expect(!WatchGym.restScreenTaps(end: t(0), now: t(2)))
    // The wrist raised a minute after: the recording already tapped.
    #expect(!WatchGym.restScreenTaps(end: t(0), now: t(60)))
  }

  @Test func theStartScreensRefusedAndNotSentLists() {
    let all = [done("a"), done("b"), done("c"), done("d")]
    let states: [String: SendState] = ["a": .refused("a set's numbers are out of range."), "b": .notSent, "c": .sent]
    let lists = WatchGym.startLists(all, states: states)
    #expect(lists.refused.map(\.id) == ["a"])
    #expect(lists.notSent.map(\.id) == ["b", "d"])
  }
}
