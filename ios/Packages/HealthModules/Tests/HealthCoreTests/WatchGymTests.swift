// The Watch's gym rules (docs/watch-gym-plan.md step 1). Expected values
// are the "Hand-written cases" in docs/decisions.md 2026-11-25 "Watch base
// (wave 1)".
import Foundation
import Testing

@testable import HealthCore

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }
private func row(_ reps: String = "", _ kg: String = "", rir: String = "", done: Bool = false, warmup: Bool = false, id: String)
  -> SetRow
{
  SetRow(reps: reps, weight: kg, isWarmup: warmup, rir: rir, done: done, doneAt: done ? "x" : nil, id: id)
}
private func set(_ ex: String, _ r: SetRow, _ at: Double) -> WatchSet { WatchSet(exerciseId: ex, row: r, changedAt: t(at)) }
private func workout(_ sets: [WatchSet], ids: [String] = ["A"], listAt: Double = 0, removed: [String: Date] = [:]) -> WatchWorkout {
  WatchWorkout(id: "w", templateId: nil, startedAt: t(0), exerciseIds: ids, exercisesChangedAt: t(listAt), sets: sets, removed: removed)
}

@Suite struct WatchGymCrownTests {
  @Test func stepsAreHalfAKiloOnEveryExercise() {
    #expect(WatchGym.crownStep(.kg) == 0.5)
    #expect(WatchGym.crownStep(.reps) == 1)
    #expect(WatchGym.crownStep(.rir) == 1)
  }

  // Expected values: hand-written in docs/decisions.md 2026-11-25 "Watch fixes: the set screen".
  @Test func turningStaysInRange() {
    #expect(WatchGym.turned(SetDraft(kg: 80), .kg, steps: 1).kg == 80.5)
    #expect(WatchGym.turned(SetDraft(kg: 80), .kg, steps: -3).kg == 78.5)
    #expect(WatchGym.turned(SetDraft(), .kg, steps: 1).kg == 0.5)
    #expect(WatchGym.turned(SetDraft(kg: 1999.5), .kg, steps: 2).kg == 2000)
    #expect(WatchGym.turned(SetDraft(kg: 0.5), .kg, steps: -2).kg == 0)
    #expect(WatchGym.turned(SetDraft(reps: 8), .reps, steps: -1).reps == 7)
    #expect(WatchGym.turned(SetDraft(reps: 0), .reps, steps: -1).reps == 0)
    #expect(WatchGym.turned(SetDraft(rir: 5), .rir, steps: 1).rir == 5)
    #expect(WatchGym.turned(SetDraft(rir: 0), .rir, steps: -1).rir == 0)
    // An empty RIR starts from the default 2.
    #expect(WatchGym.turned(SetDraft(), .rir, steps: 1).rir == 3)
  }
}

@Suite struct WatchGymSetTests {
  let last = [LastSet(reps: 5, weightKg: 80, rir: 1)]

  @Test func theNextSet() {
    let w = workout(
      [set("A", row("5", "80", done: true, id: "a1"), 0), set("A", row(id: "a2"), 0), set("B", row(id: "b1"), 0)], ids: ["A", "B"])
    #expect(WatchGym.nextSet(w, current: nil) == SetPlace(exerciseId: "A", index: 1))
    #expect(WatchGym.nextSet(w, current: "B") == SetPlace(exerciseId: "B", index: 0))
    var allA = w
    allA.sets[1].row.done = true
    #expect(WatchGym.nextSet(allA, current: "A") == SetPlace(exerciseId: "B", index: 0))
    allA.sets[2].row.done = true
    #expect(WatchGym.nextSet(allA, current: "A") == nil)
  }

  @Test func theDraftOpensWithLastTime() {
    #expect(WatchGym.draft(row(id: "r"), hint: SetHint(last[0]), showRir: true) == SetDraft(kg: 80, reps: 5, rir: 1))
    #expect(WatchGym.draft(row(id: "r"), hint: nil, showRir: true) == SetDraft(kg: nil, reps: nil, rir: 2))
    #expect(WatchGym.draft(row(id: "r"), hint: SetHint(last[0]), showRir: false) == SetDraft(kg: 80, reps: 5, rir: nil))
  }

  @Test func lastTimeCountsWorkingSetsOnly() {
    let rows = [row(warmup: true, id: "w"), row(id: "1"), row(id: "2")]
    let prev = [LastSet(reps: 5, weightKg: 80), LastSet(reps: 4, weightKg: 82.5)]
    #expect(WatchGym.lastFor(rows, index: 0, last: prev) == nil)
    #expect(WatchGym.lastFor(rows, index: 1, last: prev) == SetHint(prev[0]))
    #expect(WatchGym.lastFor(rows, index: 2, last: prev) == SetHint(prev[1]))
  }

  @Test func logSetWritesTheDraftThroughToggleDone() throws {
    let w = workout([set("A", row(id: "a1"), 0)])
    let place = SetPlace(exerciseId: "A", index: 0)
    let logged = try #require(
      WatchGym.logSet(w, place, draft: SetDraft(kg: 22.5, reps: 8), hint: SetHint(last[0]), showRir: true, at: t(60)))
    #expect(logged.sets[0].row.weight == "22,5")
    #expect(logged.sets[0].row.reps == "8")
    #expect(logged.sets[0].row.rir == "1")
    #expect(logged.sets[0].row.done)
    #expect(logged.sets[0].row.doneAt == Timestamp.iso(t(60)))
    #expect(logged.sets[0].changedAt == t(60))
    let rir3 = WatchGym.logSet(w, place, draft: SetDraft(kg: 22.5, reps: 8, rir: 3), hint: SetHint(last[0]), showRir: true, at: t(60))
    #expect(rir3?.sets[0].row.rir == "3")
    let noRir = WatchGym.logSet(w, place, draft: SetDraft(kg: 22.5, reps: 8, rir: 3), hint: SetHint(last[0]), showRir: false, at: t(60))
    #expect(noRir?.sets[0].row.rir == "")
    #expect(WatchGym.logSet(logged, place, draft: SetDraft(kg: 1), hint: nil, showRir: true, at: t(70)) == nil)
    #expect(WatchGym.logSet(w, place, draft: SetDraft(), hint: nil, showRir: true, at: t(70)) == nil)

    let (back, draft) = try #require(WatchGym.untick(rir3!, place, at: t(90)))
    #expect(back.sets[0].row == SetRow(id: "a1"))
    #expect(back.sets[0].changedAt == t(90))
    #expect(draft == SetDraft(kg: 22.5, reps: 8, rir: 3))
  }

  @Test func restRunsExceptAfterTheExercisesLastSet() {
    #expect(WatchGym.restsAfterLog([row(done: true, id: "1"), row(id: "2")], index: 1, restAfterLastSet: false) == false)
    #expect(WatchGym.restsAfterLog([row(done: true, id: "1"), row(id: "2")], index: 1, restAfterLastSet: true))
    #expect(WatchGym.restsAfterLog([row(id: "1"), row(id: "2")], index: 0, restAfterLastSet: false))
    // Set 2 skipped, set 3 logged: the exercise's last set (2026-11-28), with the switch it rests.
    let skipped = [row(done: true, id: "1"), row(id: "2"), row(id: "3")]
    #expect(WatchGym.restsAfterLog(skipped, index: 2, restAfterLastSet: false) == false)
    #expect(WatchGym.restsAfterLog(skipped, index: 2, restAfterLastSet: true))
    // Back at set 2 with set 3 still open: not the last.
    #expect(WatchGym.restsAfterLog(skipped, index: 1, restAfterLastSet: false))
  }

  // Expected orders: hand-written in docs/decisions.md 2026-11-28 "Watch: Skip set, the order, the crown".
  @Test func afterASetTheScreenOnlyMovesForward() {
    func p(_ ex: String, _ n: Int) -> SetPlace { SetPlace(exerciseId: ex, index: n - 1) }
    // A 3 sets, B 2, C 2; `done` names the logged ones.
    func w(_ done: Set<String>) -> WatchWorkout {
      let all = ["a1", "a2", "a3", "b1", "b2", "c1", "c2"]
      return workout(
        all.map { set(String($0.prefix(1)).uppercased(), row("5", "80", done: done.contains($0), id: $0), 0) }, ids: ["A", "B", "C"])
    }
    // In order: A1 → A2, A3 → B1, C2 → the list.
    #expect(WatchGym.nextAfter(w(["a1"]), p("A", 1)) == p("A", 2))
    #expect(WatchGym.nextAfter(w(["a1", "a2", "a3"]), p("A", 3)) == p("B", 1))
    #expect(WatchGym.nextAfter(w(["a1", "a2", "a3", "b1", "b2", "c1", "c2"]), p("C", 2)) == nil)
    // A2 and A3 left open, B logged by hand: B1 → B2, B2 → C1, never back to A2.
    #expect(WatchGym.nextAfter(w(["a1", "b1"]), p("B", 1)) == p("B", 2))
    #expect(WatchGym.nextAfter(w(["a1", "b1", "b2"]), p("B", 2)) == p("C", 1))
    // The last exercise's last set with A2, A3 open: the list.
    #expect(WatchGym.nextAfter(w(["a1", "b1", "b2", "c1", "c2"]), p("C", 2)) == nil)
    // A2 skipped, A3 logged: on to B1, not back to A2.
    #expect(WatchGym.nextAfter(w(["a1", "a3"]), p("A", 3)) == p("B", 1))
    // Paged back to A by hand: A2 logged → A3; with A3 done too → B (all done) → C1.
    #expect(WatchGym.nextAfter(w(["a1", "a2", "b1", "b2"]), p("A", 2)) == p("A", 3))
    #expect(WatchGym.nextAfter(w(["a1", "a2", "a3", "b1", "b2"]), p("A", 2)) == p("C", 1))
    // The next exercise opens at its first open set: B1 done by hand → B2.
    #expect(WatchGym.nextAfter(w(["a1", "a2", "a3", "b1"]), p("A", 3)) == p("B", 2))
    // Skip set (nothing logged) moves the same way: A1 open, skipped → A2; C2 skipped → the list.
    #expect(WatchGym.nextAfter(w([]), p("A", 1)) == p("A", 2))
    #expect(WatchGym.nextAfter(w([]), p("C", 2)) == nil)
  }

  @Test func startAddExerciseAndAddSet() {
    let snap = WatchGymSnapshot(
      templates: [], exercises: ["A", "B", "C"].map {
        WatchExercise(id: $0, name: $0, isDumbbell: false, incrementKg: 2.5, restSeconds: 90, lastSets: [], lastAt: nil)
      }, showRir: true, restAfterLastSet: false, accent: "#e8590c", madeAt: t(0))
    let tpl = WatchTemplate(
      id: "T", name: "Push",
      rows: [WatchTemplateRow(exerciseId: "A", targetSets: 3), WatchTemplateRow(exerciseId: "B", targetSets: 0),
             WatchTemplateRow(exerciseId: "X", targetSets: 2)])
    let w = WatchGym.start(id: "w", template: tpl, snapshot: snap, at: t(0))
    #expect(w.exerciseIds == ["A", "B"])
    #expect(w.rows("A").count == 3 && w.rows("B").count == 1)
    #expect(WatchGym.start(id: "e", template: nil, snapshot: snap, at: t(0)).exerciseIds.isEmpty)
    let c = WatchGym.addExercise(w, "C", at: t(5))
    #expect(c.exerciseIds == ["A", "B", "C"] && c.rows("C").count == 3 && c.exercisesChangedAt == t(5))
    #expect(WatchGym.addExercise(c, "A", at: t(9)) == c)
    let plus = WatchGym.addSet(c, "A", at: t(7))
    #expect(plus.rows("A").count == 4)
    #expect(plus.sets[3].exerciseId == "A" && plus.sets[4].exerciseId == "B")
  }

  // The 2026-11-28 fault: Start labelled the first template "last used"
  // even when no workout had ever started from it.
  @Test func lastUsedLabelOnlyOnAUsedTemplate() {
    func tpl(_ id: String, _ at: Double?) -> WatchTemplate { WatchTemplate(id: id, name: id, rows: [], lastUsedAt: at.map(t)) }
    #expect(WatchGym.lastUsedId([tpl("A", nil), tpl("B", nil)]) == nil)
    #expect(WatchGym.lastUsedId([]) == nil)
    #expect(WatchGym.lastUsedId([tpl("A", nil), tpl("B", 50)]) == "B")
    #expect(WatchGym.lastUsedId([tpl("A", 10), tpl("B", 90), tpl("C", nil)]) == "B")
    // A snapshot from a phone without the field: every template never used.
    let old = #"{"id":"A","name":"Push","rows":[]}"#.data(using: .utf8)!
    #expect(try! JSONDecoder().decode(WatchTemplate.self, from: old).lastUsedAt == nil)
  }
}

@Suite struct WatchGymLastTimeTests {
  let ex = WatchExercise(
    id: "A", name: "Bench", isDumbbell: false, incrementKg: 2.5, restSeconds: 90,
    lastSets: [LastSet(reps: 5, weightKg: 80)], lastAt: t(100))

  func unsent(_ start: Double, _ sets: [WatchSet], deleted: Bool = false) -> WatchWorkout {
    WatchWorkout(id: "u\(start)", templateId: nil, startedAt: t(start), exerciseIds: ["A"], exercisesChangedAt: t(start),
                 sets: sets, deleted: deleted)
  }

  @Test func anUnsentWorkoutNewerThanTheSnapshotCounts() {
    let logged = [set("A", row("5", "60", warmup: true, id: "w").withDone, 200),
                  set("A", row("5", "85", rir: "1", done: true, id: "1"), 200), set("A", row(id: "2"), 200)]
    #expect(WatchGym.lastSets(ex, unsent: [unsent(200, logged)], before: t(300)) == [LastSet(reps: 5, weightKg: 85, rir: 1)])
    // Older than the snapshot's last time, only unlogged rows, deleted, or the running workout itself: the snapshot's.
    #expect(WatchGym.lastSets(ex, unsent: [unsent(50, logged)], before: t(300)) == ex.lastSets)
    #expect(WatchGym.lastSets(ex, unsent: [unsent(200, [set("A", row("5", "85", id: "1"), 200)])], before: t(300)) == ex.lastSets)
    #expect(WatchGym.lastSets(ex, unsent: [unsent(200, logged, deleted: true)], before: t(300)) == ex.lastSets)
    #expect(WatchGym.lastSets(ex, unsent: [unsent(300, logged)], before: t(300)) == ex.lastSets)
    // The newest of two unsent.
    let newer = [set("A", row("6", "87,5", done: true, id: "9"), 250)]
    #expect(WatchGym.lastSets(ex, unsent: [unsent(200, logged), unsent(250, newer)], before: t(300))
      == [LastSet(reps: 6, weightKg: 87.5, rir: nil)])
  }
}

@Suite struct WatchGymMergeTests {
  @Test func setsLoggedOnOneSideAndEditedOnTheOtherBothStay() {
    let base = [set("A", row(id: "s1"), 0), set("A", row(id: "s2"), 0)]
    var watch = workout(base)
    watch.sets[0] = set("A", row("8", "60", done: true, id: "s1"), 10)
    var phone = workout(base)
    phone.sets[1] = set("A", row("10", "50", done: true, id: "s2"), 12)
    for m in [WatchGym.merge(watch, phone), WatchGym.merge(phone, watch)] {
      #expect(m.sets.map(\.row.reps) == ["8", "10"])
    }
  }

  @Test func theSameSetChangedOnBothTakesTheLater() {
    let watch = workout([set("A", row("8", "60", done: true, id: "s1"), 10)])
    let phone = workout([set("A", row("10", "60", done: true, id: "s1"), 12)])
    #expect(WatchGym.merge(watch, phone).sets.map(\.row.reps) == ["10"])
    #expect(WatchGym.merge(phone, watch).sets.map(\.row.reps) == ["10"])
  }

  @Test func aTieKeepsTheReceivers() {
    let watch = workout([set("A", row("8", "60", done: true, id: "s1"), 10)])
    let phone = workout([set("A", row("10", "60", done: true, id: "s1"), 10)])
    #expect(WatchGym.merge(watch, phone).sets.map(\.row.reps) == ["8"])
    #expect(WatchGym.merge(phone, watch).sets.map(\.row.reps) == ["10"])
    // A removal against an edit at the same time: the receiver's too.
    let gone = workout([], removed: ["s1": t(10)])
    #expect(WatchGym.merge(watch, gone).sets.count == 1)
    #expect(WatchGym.merge(gone, watch).sets.isEmpty)
  }

  @Test func aRemovalAgainstALaterAndAnEarlierEdit() {
    let removed = workout([], removed: ["s1": t(10)])
    let laterEdit = workout([set("A", row("8", "60", done: true, id: "s1"), 12)])
    for m in [WatchGym.merge(removed, laterEdit), WatchGym.merge(laterEdit, removed)] {
      #expect(m.sets.map(\.id) == ["s1"])
      #expect(m.removed.isEmpty)
    }
    let earlierEdit = workout([set("A", row("8", "60", done: true, id: "s1"), 8)])
    for m in [WatchGym.merge(removed, earlierEdit), WatchGym.merge(earlierEdit, removed)] {
      #expect(m.sets.isEmpty)
      #expect(m.removed == ["s1": t(10)])
    }
  }

  @Test func aNewSetFromTheOtherSideComesAfterMine() {
    let mine = workout([set("A", row(id: "s1"), 0), set("B", row(id: "b1"), 0)], ids: ["A", "B"])
    var theirs = mine
    theirs.sets.append(set("A", row("5", "40", done: true, id: "s9"), 20))
    let m = WatchGym.merge(mine, theirs)
    #expect(m.rows("A").map(\.id) == ["s1", "s9"])
  }

  @Test func theExerciseListByItsOwnTimeNeverDroppingOneWithSets() {
    let watch = workout([set("B", row("5", "40", done: true, id: "b1"), 6)], ids: ["A", "B"], listAt: 5)
    let phone = workout([], ids: ["A", "C"], listAt: 12)
    #expect(WatchGym.merge(watch, phone).exerciseIds == ["A", "C", "B"])
    #expect(WatchGym.merge(watch, phone).exercisesChangedAt == t(12))
    let olderPhone = workout([], ids: ["C"], listAt: 3)
    #expect(WatchGym.merge(watch, olderPhone).exerciseIds == ["A", "B"])
    // B only has empty planned rows on the Watch; the phone removed B later.
    let planned = workout([set("A", row(id: "a1"), 0), set("B", row(id: "b1"), 0)], ids: ["A", "B"], listAt: 0)
    let phoneDropsB = workout([], ids: ["A"], listAt: 12)
    for m in [WatchGym.merge(planned, phoneDropsB), WatchGym.merge(phoneDropsB, planned)] {
      #expect(m.exerciseIds == ["A"])
      #expect(m.sets.map(\.id) == ["a1"])
    }
  }

  @Test func doneByItsOwnTime() {
    let watch = workout([])
    var phone = workout([])
    phone = WatchGym.finish(phone, at: t(20))
    #expect(WatchGym.merge(watch, phone).finishedAt == t(20))
    // Done on the Watch at 20, undone on the phone at 25: not done.
    let watchDone = WatchGym.finish(watch, at: t(20))
    var undone = workout([])
    undone.doneChangedAt = t(25)
    #expect(WatchGym.merge(watchDone, undone).finishedAt == nil)
    #expect(WatchGym.merge(undone, watchDone).finishedAt == nil)
    // Deleted on either side stays deleted.
    var del = workout([])
    del.deleted = true
    #expect(WatchGym.merge(watch, del).deleted && WatchGym.merge(del, watch).deleted)
  }

  @Test func itSurvivesJSON() throws {
    let w = WatchGym.finish(workout([set("A", row("5", "80", done: true, id: "s1"), 10)], removed: ["x": t(3)]), at: t(30))
    let back = try JSONDecoder().decode(WatchWorkout.self, from: JSONEncoder().encode(w))
    #expect(back == w)
  }
}

extension SetRow {
  fileprivate var withDone: SetRow {
    var r = self
    r.done = true
    return r
  }
}
