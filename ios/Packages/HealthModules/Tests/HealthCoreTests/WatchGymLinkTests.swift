// The link's shared rules (docs/watch-gym-plan.md step 2). Expected values
// are the "Hand-written cases" in docs/decisions.md 2026-11-25 "Watch link
// (wave 2, A)".
import Foundation
import Testing

@testable import HealthCore

private func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }
private func row(_ reps: String = "", _ kg: String = "", rir: String = "", done: Bool = false, id: String) -> SetRow {
  SetRow(reps: reps, weight: kg, rir: rir, done: done, doneAt: done ? "2027-01-15T08:00:00Z" : nil, id: id)
}
private func set(_ ex: String, _ r: SetRow, _ at: Double) -> WatchSet { WatchSet(exerciseId: ex, row: r, changedAt: t(at)) }
private func workout(_ sets: [WatchSet], ids: [String] = ["A"], removed: [String: Date] = [:]) -> WatchWorkout {
  WatchWorkout(id: "w", templateId: "tpl", startedAt: t(0), exerciseIds: ids, exercisesChangedAt: t(0), sets: sets, removed: removed)
}

@Suite struct WatchGymLinkTests {
  /// Settings → Devices → Watch app, the states rarely seen (decisions.md
  /// 2026-11-28 "Watch app in Devices").
  @Test func watchAppStatusPicksTheRareStates() {
    func pick(demo: Bool = false, supported: Bool = true, activated: Bool = true, paired: Bool = true, installed: Bool = true) -> WatchAppStatus? {
      WatchAppStatus.pick(demo: demo, supported: supported, activated: activated, paired: paired, installed: installed)
    }
    #expect(pick() == .installed)
    #expect(pick(installed: false) == .notInstalled)
    #expect(pick(paired: false, installed: false) == .notPaired)
    // Before activation paired and installed read false: no status yet.
    #expect(pick(activated: false, paired: false, installed: false) == nil)
    #expect(pick(supported: false, activated: false, paired: false, installed: false) == .notPaired)
    // The demo says so whatever the Watch.
    #expect(pick(demo: true) == .demo)
    #expect(pick(demo: true, activated: false) == .demo)
  }

  @Test func sameContentReadsNumbersAsThePhoneSavesThem() {
    let watch = workout([set("A", row("5", "80", done: true, id: "a1"), 10), set("A", row(id: "a2"), 0)])
    // The phone's copy: weight read back as "80", the empty row after, no template.
    var phone = workout([set("A", row(id: "a2"), 0), set("A", row("5", "80,0", done: true, id: "a1"), 10)])
    phone = WatchWorkout(
      id: phone.id, templateId: nil, startedAt: phone.startedAt, exerciseIds: phone.exerciseIds,
      exercisesChangedAt: phone.exercisesChangedAt, sets: phone.sets)
    #expect(WatchGym.sameContent(watch, phone))
    // A different change time, a removal or Done is not the same.
    #expect(!WatchGym.sameContent(watch, workout([set("A", row("5", "80", done: true, id: "a1"), 11), set("A", row(id: "a2"), 0)])))
    #expect(!WatchGym.sameContent(watch, workout(watch.sets, removed: ["x": t(5)])))
    #expect(!WatchGym.sameContent(watch, WatchGym.finish(watch, at: t(20))))
  }

  @Test func theWatchTakesThePhonesCopy() {
    let mine = workout([set("A", row("5", "80", done: true, id: "a1"), 10), set("A", row("6", "80", done: true, id: "a2"), 30)])
    // The phone edited a1 at 20 and hasn't seen a2 (logged at 30).
    let phone = workout([set("A", row("5", "85", done: true, id: "a1"), 20)])
    let (merged, phoneHasAll) = WatchGym.takePhoneCopy(mine: mine, phone: phone)
    #expect(merged.sets.map(\.row.weight) == ["85", "80"])
    #expect(!phoneHasAll)
    // The phone's reply holding everything: nothing left to send.
    let (again, all) = WatchGym.takePhoneCopy(mine: merged, phone: merged)
    #expect(again == merged)
    #expect(all)
    // No copy of its own (the phone's edit to a workout the Watch dropped).
    #expect(WatchGym.takePhoneCopy(mine: nil, phone: phone) == (phone, true))
  }

  @Test func aDeleteOnThePhoneLeavesNothingToSend() {
    let mine = workout([set("A", row("5", "80", done: true, id: "a1"), 10), set("A", row(id: "a2"), 0)])
    // The phone's deleted copy: no list, no sets (`watchWorkout(id:)`).
    var phone = workout([], ids: [])
    phone.deleted = true
    let (merged, phoneHasAll) = WatchGym.takePhoneCopy(mine: mine, phone: phone)
    #expect(merged.deleted)
    #expect(phoneHasAll)
  }

  @Test func thePhoneScreenTakesInTheSavedRows() {
    let screen: SessionSets.Plan = (
      ["A", "C"],
      [
        "A": [row("5", "80", done: true, id: "a1"), row("5", "80", done: true, id: "gone"), row(id: "plus")],
        "C": [row(id: "c1")],
      ]
    )
    // The database now: a1 edited on the Watch, `gone` removed there, a2 and
    // B's b1 logged there.
    let saved: SessionSets.Plan = (
      ["A", "B"],
      ["A": [row("5", "82,5", done: true, id: "a1"), row("4", "82,5", done: true, id: "a2")], "B": [row("8", "40", done: true, id: "b1")]]
    )
    let out = WatchGym.takeIn(screen: screen, saved: saved)
    #expect(out.ids == ["A", "B", "C"])
    #expect(out.rowsByEx["A"]?.map(\.id) == ["a1", "a2", "plus"])
    #expect(out.rowsByEx["A"]?.first?.weight == "82,5")
    #expect(out.rowsByEx["B"]?.map(\.id) == ["b1"])
    #expect(out.rowsByEx["C"]?.map(\.id) == ["c1"])
  }

  @Test func anEditWhileAWatchChangeWaitedWins() {
    let before = [row("5", "80", done: true, id: "a1"), row("5", "80", done: true, id: "a2"), row("5", "80", done: true, id: "a3")]
    // The user types 9 reps in a1 and removes a3; the Watch had changed a1
    // to 82,5, removed a2 and logged a4.
    let after = [row("9", "80", done: true, id: "a1"), row("5", "80", done: true, id: "a2")]
    let takenIn = [row("5", "82,5", done: true, id: "a1"), row("5", "80", done: true, id: "a3"), row("6", "80", done: true, id: "a4")]
    let out = WatchGym.keepEdits(takenIn: takenIn, before: before, after: after)
    #expect(out.map(\.id) == ["a1", "a4"])
    #expect(out.first?.reps == "9")
    #expect(out.first?.weight == "80")
    // Nothing edited: the taken-in rows as they are.
    #expect(WatchGym.keepEdits(takenIn: takenIn, before: before, after: before) == takenIn)
  }

  @Test func thePhoneScreenOpensWithTheWatchsOwnRows() {
    let saved = [row("5", "80", done: true, id: "a1")]
    #expect(WatchGym.screenRows(saved: saved, planned: ["a2", "a3"])?.map(\.id) == ["a1", "a2", "a3"])
    #expect(WatchGym.screenRows(saved: saved, planned: ["a2", "a3"])?.last == SetRow(id: "a3"))
    // A planned id already saved isn't doubled; no rows at all: the screen's own.
    #expect(WatchGym.screenRows(saved: saved, planned: ["a1"])?.map(\.id) == ["a1"])
    #expect(WatchGym.screenRows(saved: [], planned: []) == nil)
  }

  @Test func payloadsSurviveTheTrip() throws {
    let w = workout([set("A", row("5", "80", done: true, id: "a1"), 0.123_456_789)])
    let reply = WatchReply(workoutId: "w", result: .merged, workout: w)
    let back = try WatchLinkPayload.decode(WatchReply.self, try WatchLinkPayload.encode(reply))
    #expect(back == reply)
    #expect(back.workout?.sets.first?.changedAt == w.sets.first?.changedAt)
    let erased = WatchReply(workoutId: "w", result: .refused, erased: t(0.5))
    #expect(try WatchLinkPayload.decode(WatchReply.self, try WatchLinkPayload.encode(erased)) == erased)
    // A reply from a build before Delete all reached the Watch: no flag.
    let old = Data(#"{"workoutId":"w","result":"refused","reason":"RIR 0–5"}"#.utf8)
    #expect(try WatchLinkPayload.decode(WatchReply.self, old).erased == nil)
  }

  /// Delete all and the Watch (decisions.md 2026-12-07 "The audit's Delete
  /// all findings, step 3: the Watch", hand-worked): Delete all at t(100); a workout started at
  /// t(99) is erased, t(101) is not, t(100) itself is not (not before it).
  @Test func deleteAllErasesWhatBeganBeforeIt() {
    func started(_ s: Double, id: String = "w") -> WatchWorkout {
      WatchWorkout(id: id, templateId: nil, startedAt: t(s), exerciseIds: [], exercisesChangedAt: t(s), sets: [])
    }
    let at = t(100)
    #expect(WatchGym.phoneRefusesAsErased(started(99), erasedAt: at, inDatabase: false))
    #expect(!WatchGym.phoneRefusesAsErased(started(101), erasedAt: at, inDatabase: false))
    #expect(!WatchGym.phoneRefusesAsErased(started(100), erasedAt: at, inDatabase: false))
    // Already in the database (a backup file restored after Delete all): synced.
    #expect(!WatchGym.phoneRefusesAsErased(started(99), erasedAt: at, inDatabase: true))
    // Delete all never ran on this phone.
    #expect(!WatchGym.phoneRefusesAsErased(started(99), erasedAt: nil, inDatabase: false))
    // On the Watch: the snapshot made before it goes, the next database's stays.
    #expect(WatchGym.erased(t(99.999), erasedAt: at))
    #expect(!WatchGym.erased(t(100), erasedAt: at))
    let kept = [started(50, id: "a"), started(99, id: "b"), started(100, id: "c"), started(130, id: "d")]
    #expect(WatchGym.erasedIds(kept, erasedAt: at) == ["a", "b"])
    // The same erasedAt again, after "a" and "b" were cleared: nothing more.
    #expect(WatchGym.erasedIds(kept.filter { !["a", "b"].contains($0.id) }, erasedAt: at).isEmpty)
  }
}
