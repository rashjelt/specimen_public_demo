// A new exercise made on the Watch (docs/watch-new-exercise-plan.md step 1).
// Expected values are by hand: the plan's rules stated in each test.
import Foundation
import Testing

@testable import HealthCore

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }
private func workout(id: String = "w", ids: [String] = []) -> WatchWorkout {
  WatchWorkout(id: id, templateId: nil, startedAt: t(0), exerciseIds: ids, exercisesChangedAt: t(0))
}
private let glutes = ExerciseMuscles(primary: "Glutes", secondary: [])
private func made(_ id: String, _ name: String = "Hip thrust", equipment: String = "Machine") -> WatchNewExercise {
  WatchNewExercise(id: id, name: name, muscles: glutes, equipment: equipment)
}
private func snapshot(_ exercises: [WatchExercise]) -> WatchGymSnapshot {
  WatchGymSnapshot(templates: [], exercises: exercises, showRir: false, restAfterLastSet: false, accent: "#ff9f0a", madeAt: t(0))
}
private func known(_ id: String, _ name: String) -> WatchExercise {
  WatchExercise(id: id, name: name, isDumbbell: false, incrementKg: 2.5, restSeconds: 90, lastSets: [], lastAt: nil)
}

@Suite struct WatchGymNewExerciseTests {
  @Test func theNameRuleIsThePhones() {
    #expect(ExerciseName.clean("  Hip thrust ") == "Hip thrust")
    #expect(ExerciseName.clean("   ") == nil)
    #expect(ExerciseName.clean(String(repeating: "a", count: 120)) != nil)
    #expect(ExerciseName.clean(String(repeating: "a", count: 121)) == nil)
  }

  @Test func madeIsInTheWorkoutWithThreeEmptyRows() {
    let w = WatchGym.makeExercise(workout(ids: ["A"]), made("n1"), at: t(5))
    #expect(w.exerciseIds == ["A", "n1"])
    #expect(w.rows("n1").count == 3)
    #expect(w.rows("n1").allSatisfy { !$0.done })
    #expect(w.newExercises == [made("n1")])
    #expect(w.exercisesChangedAt == t(5))
    // Made twice (a double tap): once.
    #expect(WatchGym.makeExercise(w, made("n1"), at: t(6)).newExercises?.count == 1)
  }

  @Test func anInvalidOneChangesNothing() {
    let w = workout(ids: ["A"])
    #expect(WatchGym.makeExercise(w, made("n1", "  "), at: t(5)) == w)
    #expect(WatchGym.makeExercise(w, made("n1", equipment: "Rope"), at: t(5)) == w)
    let badMuscle = WatchNewExercise(id: "n1", name: "X", muscles: ExerciseMuscles(primary: "Neck", secondary: []), equipment: "Machine")
    #expect(WatchGym.makeExercise(w, badMuscle, at: t(5)) == w)
  }

  @Test func theMergeKeepsBothCopiesMadeExercises() {
    let a = WatchGym.makeExercise(workout(), made("n1"), at: t(5))
    let b = WatchGym.makeExercise(workout(), made("n2", "Leg curl"), at: t(6))
    #expect(WatchGym.merge(a, b).newExercises?.map(\.id) == ["n1", "n2"])
    // The phone's copy carries none: the Watch's stay.
    #expect(WatchGym.merge(a, workout()).newExercises?.map(\.id) == ["n1"])
    #expect(WatchGym.merge(workout(), workout()).newExercises == nil)
  }

  @Test func aPhoneCopyWithoutThemHoldsEverything() {
    let mine = WatchGym.makeExercise(workout(), made("n1"), at: t(5))
    var phone = mine
    phone.newExercises = nil
    let (merged, phoneHasAll) = WatchGym.takePhoneCopy(mine: mine, phone: phone)
    #expect(phoneHasAll)
    #expect(merged.newExercises?.map(\.id) == ["n1"])
  }

  @Test func aCopyFromBeforeDecodes() throws {
    let data = try WatchLinkPayload.encode(workout(ids: ["A"]))
    #expect(!String(decoding: data, as: UTF8.self).contains("newExercises"))
    let back = try WatchLinkPayload.decode(WatchWorkout.self, data)
    #expect(back.newExercises == nil)
    let withOne = WatchGym.makeExercise(workout(), made("n1"), at: t(5))
    #expect(try WatchLinkPayload.decode(WatchWorkout.self, try WatchLinkPayload.encode(withOne)) == withOne)
  }

  @Test func madeInOneWorkoutIsListedInTheNextUntilTheSnapshotHoldsIt() {
    let first = WatchGym.makeExercise(workout(id: "w1"), made("n1"), at: t(5))
    var deleted = WatchGym.makeExercise(workout(id: "w0"), made("n0", "Gone"), at: t(1))
    deleted.deleted = true
    let snap = snapshot([known("A", "Bench press")])
    let madeNow = WatchGym.madeExercises([first, first, deleted], snapshot: snap)
    #expect(madeNow.map(\.id) == ["n1"])
    let choices = WatchGym.addChoices(snapshot: snap, made: madeNow, inWorkout: [])
    #expect(choices.map(\.id) == ["A", "n1"])
    // Its own rest and step: the phone's default 60 s, a machine's 2,5 kg.
    #expect(choices[1].restSeconds == 60 && choices[1].incrementKg == Equipment.step("Machine"))
    // In the running workout: not offered again.
    #expect(WatchGym.addChoices(snapshot: snap, made: madeNow, inWorkout: ["n1"]).map(\.id) == ["A"])
    // The phone took it in: the snapshot's copy only, once.
    let taken = snapshot([known("A", "Bench press"), known("n1", "Hip thrust")])
    #expect(WatchGym.madeExercises([first], snapshot: taken).isEmpty)
    let after = WatchGym.addChoices(snapshot: taken, made: WatchGym.madeExercises([first], snapshot: taken), inWorkout: [])
    #expect(after.map(\.id) == ["A", "n1"])
  }

  @Test func reusedInTheNextWorkoutItCarriesItsDetails() {
    let first = WatchGym.makeExercise(workout(id: "w1"), made("n1"), at: t(5))
    let madeNow = WatchGym.madeExercises([first], snapshot: snapshot([]))
    let second = WatchGym.add(workout(id: "w2"), "n1", made: madeNow, at: t(100))
    #expect(second.exerciseIds == ["n1"])
    #expect(second.newExercises == [made("n1")])
    // One the snapshot holds goes in by id alone.
    let known = WatchGym.add(workout(id: "w3"), "A", made: madeNow, at: t(100))
    #expect(known.exerciseIds == ["A"] && known.newExercises == nil)
  }

  @Test func aMusclesRowStepsThroughItsShares() {
    // – → 1 → ¾ → ½ → ¼ → –
    let one = glutes.stepping("Hamstrings")
    #expect(one.level("Hamstrings") == 1)
    let threeQ = one.stepping("Hamstrings")
    #expect(threeQ.level("Hamstrings") == 0.75)
    let half = threeQ.stepping("Hamstrings")
    #expect(half.level("Hamstrings") == 0.5)
    let quarter = half.stepping("Hamstrings")
    #expect(quarter.level("Hamstrings") == 0.25)
    let off = quarter.stepping("Hamstrings")
    #expect(off.level("Hamstrings") == nil)
    #expect(off == glutes)
    // The last muscle at 1 stays.
    #expect(glutes.stepping("Glutes") == glutes)
    // The primary stepped to ¾ while another is at 1: that one becomes the primary.
    let moved = one.stepping("Glutes")
    #expect(moved.primary == "Hamstrings")
    #expect(moved.level("Glutes") == 0.75)
    #expect(moved.stepping("Neck") == moved)
  }
}
