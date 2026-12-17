// Expected values: the hand calculation in docs/decisions.md 2026-12-09
// "A Watch workout left open" (start 10:00 = t(0), times in seconds).
import Foundation
import Testing

@testable import HealthCore

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }
private func set(_ id: String, at s: Double) -> WatchSet {
  WatchSet(exerciseId: "A", row: SetRow(id: id), changedAt: t(s))
}
private func workout(sets: [WatchSet] = [], removed: [String: Date] = [:], exercisesAt: Double = 0) -> WatchWorkout {
  WatchWorkout(
    id: "w", templateId: nil, startedAt: t(0), exerciseIds: ["A"], exercisesChangedAt: t(exercisesAt), sets: sets,
    removed: removed)
}

@Suite struct WatchGymForgottenTests {
  @Test func twoHoursAfterTheLastSet() {
    // Last set 10:42 (t(2520)); 2 h later is 12:42 (t(9720)).
    let w = workout(sets: [set("a1", at: 1200), set("a2", at: 2520)])
    #expect(WatchGym.lastChange(w) == t(2520))
    #expect(WatchGym.forgottenAt(w) == t(9720))
    #expect(WatchGym.forgotten(w, now: t(9719)) == nil)
    // Done one second after the last change: 10:42:01.
    #expect(WatchGym.forgotten(w, now: t(9720)) == t(2521))
    #expect(WatchGym.forgotten(w, now: t(200_000)) == t(2521))
  }

  @Test func aPhoneEditMovesIt() {
    // A set edited on the phone at 11:30 (t(5400)): forgotten from 13:30 (t(12600)).
    let w = workout(sets: [set("a1", at: 2520), set("a2", at: 5400)])
    #expect(WatchGym.forgotten(w, now: t(9720)) == nil)
    #expect(WatchGym.forgotten(w, now: t(12599)) == nil)
    #expect(WatchGym.forgotten(w, now: t(12600)) == t(5401))
  }

  @Test func noSetsCountsFromStart() {
    let w = workout()
    #expect(WatchGym.forgotten(w, now: t(7199)) == nil)
    #expect(WatchGym.forgotten(w, now: t(7200)) == t(1))
  }

  @Test func aRemovedSetAndAnAddedExerciseCount() {
    // Set removed at 11:00 (t(3600)): forgotten from 13:00 (t(10800)).
    let removed = workout(sets: [set("a1", at: 2520)], removed: ["a2": t(3600)])
    #expect(WatchGym.forgotten(removed, now: t(10799)) == nil)
    #expect(WatchGym.forgotten(removed, now: t(10800)) == t(3601))
    // Exercise added at 10:50 (t(3000)): forgotten from 12:50 (t(10200)).
    let added = workout(sets: [set("a1", at: 2520)], exercisesAt: 3000)
    #expect(WatchGym.forgotten(added, now: t(10199)) == nil)
    #expect(WatchGym.forgotten(added, now: t(10200)) == t(3001))
  }

  @Test func aFinishedWorkoutIsNeverForgotten() {
    let w = WatchGym.finish(workout(sets: [set("a1", at: 2520)]), at: t(3000))
    #expect(WatchGym.forgotten(w, now: t(200_000)) == nil)
  }

  @Test func aRecordingStartedAfterDoneHoldsNothing() {
    // Done 10:42:01; recording from 10:00 holds it, one restarted at 11:12 or exactly at Done doesn't.
    #expect(WatchGym.recordingHoldsWorkout(done: t(2521), recordingStart: t(0)))
    #expect(!WatchGym.recordingHoldsWorkout(done: t(2521), recordingStart: t(4320)))
    #expect(!WatchGym.recordingHoldsWorkout(done: t(2521), recordingStart: t(2521)))
  }

  @Test func aShorterLimitForTheSimulator() {
    // 1 min: forgotten at 10:43 (t(2580)).
    let w = workout(sets: [set("a1", at: 2520)])
    #expect(WatchGym.forgotten(w, now: t(2579), after: 1) == nil)
    #expect(WatchGym.forgotten(w, now: t(2580), after: 1) == t(2521))
  }
}
