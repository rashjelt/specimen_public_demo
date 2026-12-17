// The grey numbers (`SessionSets.hints`, workout polish step C, answer 3a),
// the Watch's draft from them, and the delete question's name. Expected
// values are the "Hand-worked cases" in docs/decisions.md 2026-11-26
// "Workout polish C: the workout screen".
import Foundation
import Testing

@testable import HealthCore

private func set(_ kg: String = "", _ reps: String = "", warmup: Bool = false, done: Bool = false) -> SetRow {
  SetRow(reps: reps, weight: kg, isWarmup: warmup, done: done)
}

private func grey(_ kg: Double?, _ reps: Double?, rir: Int = 2) -> SetHint { SetHint(weightKg: kg, reps: reps, rir: rir) }

@Suite struct SetHintTests {
  /// Last time: 80 × 8 at RIR 2, 80 × 7 at RIR 1, 75 × 8 with no RIR.
  let last = [LastSet(reps: 8, weightKg: 80, rir: 2), LastSet(reps: 7, weightKg: 80, rir: 1), LastSet(reps: 8, weightKg: 75)]

  @Test func pastLastTimesThreeSetsShowsTheSetAbove() {
    let rows = [set("40", "10", warmup: true), set(), set(), set("85", "6"), set(), set()]
    #expect(
      SessionSets.hints(rows, last: last) == [
        nil, grey(80, 8, rir: 2), grey(80, 7, rir: 1), grey(75, 8), grey(85, 6), grey(85, 6),
      ])
  }

  @Test func typedNumbersWinOverGreyOnesNumberByNumber() {
    // Set 3 typed 85 kg only: set 4 takes 85 kg typed and set 3's grey 8 reps.
    let rows = [set(), set(), set("85"), set()]
    #expect(SessionSets.hint(rows, 3, last: last) == grey(85, 8))
    // A comma weight typed, as the field takes it.
    #expect(SessionSets.hint([set(), set(), set("82,5", "6"), set()], 3, last: last) == grey(82.5, 6))
  }

  @Test func theFirstTimeFollowsTheSetAbove() {
    #expect(SessionSets.hints([set("20", "12"), set(), set()], last: []) == [grey(nil, nil), grey(20, 12), grey(20, 12)])
    #expect(SessionSets.hints([set(), set()], last: []) == [grey(nil, nil), grey(nil, nil)])
    // Reps typed alone (bodyweight): the set below gets the reps, no weight.
    #expect(SessionSets.hint([set("", "12"), set()], 1, last: []) == grey(nil, 12))
    // A logged set above counts as typed.
    #expect(SessionSets.hint([set("12", "10", done: true), set()], 1, last: []) == grey(12, 10))
    #expect(!grey(nil, nil).hasNumbers && grey(nil, 12).hasNumbers)
  }

  @Test func warmUpsGetNoneAndAreSkipped() {
    let rows = [set("40", "10", warmup: true), set(), set("60", "10"), set(warmup: true), set()]
    // Set 2 is typed, so its own grey numbers (from the empty set 1) never show.
    #expect(SessionSets.hints(rows, last: []) == [nil, grey(nil, nil), grey(nil, nil), nil, grey(60, 10)])
    // Warm-ups don't count as a set of last time's.
    #expect(SessionSets.hint([set(warmup: true), set()], 1, last: last) == grey(80, 8, rir: 2))
    #expect(SessionSets.hint([set()], 5, last: last) == nil)
  }

  @Test func tickFillsBothFromTheGreyNumbers() throws {
    let done = try #require(SessionSets.toggleDone(set(), hint: grey(85, 6), at: "t"))
    #expect(done.weight == "85" && done.reps == "6" && done.rir == "2" && done.done && done.doneAt == "t")
    let typed = try #require(SessionSets.toggleDone(set("", "5"), hint: grey(85, 6, rir: 1), at: nil))
    #expect(typed.weight == "85" && typed.reps == "5" && typed.rir == "1")
    // Nothing typed and nothing grey: ✓ does nothing.
    #expect(SessionSets.toggleDone(set(), hint: grey(nil, nil), at: nil) == nil)
    let noRir = try #require(SessionSets.toggleDone(set(), hint: grey(85, 6), at: nil, withRir: false))
    #expect(noRir.rir == "")
  }

  @Test func theWatchsDraftStartsFromTheSetAbove() {
    // Dumbbell Curl the first time: set 1 logged 12 kg × 10 at RIR 2.
    let rows = [SetRow(reps: "10", weight: "12", rir: "2", done: true), SetRow()]
    let hint = WatchGym.lastFor(rows, index: 1, last: [])
    #expect(WatchGym.draft(rows[1], hint: hint, showRir: true) == SetDraft(kg: 12, reps: 10, rir: 2))
    // Past last time's 3 sets: set 4 starts from set 3 as logged.
    let past = [set("80", "8", done: true), set("80", "7", done: true), set("77,5", "8", done: true), set()]
    #expect(
      WatchGym.draft(past[3], hint: WatchGym.lastFor(past, index: 3, last: last), showRir: true)
        == SetDraft(kg: 77.5, reps: 8, rir: 2))
    // A set last time had keeps last time's, whatever the set above says.
    #expect(
      WatchGym.draft(set(), hint: WatchGym.lastFor([set("90", "3", done: true), set()], index: 1, last: last), showRir: false)
        == SetDraft(kg: 80, reps: 7, rir: nil))
  }

  @Test func theNameWithoutItsBrackets() {
    #expect(ExerciseCatalog.withoutBrackets("Bicep Curl (Dumbbell)") == "Bicep Curl")
    #expect(ExerciseCatalog.withoutBrackets("Squat (Smith Machine)") == "Squat")
    #expect(ExerciseCatalog.withoutBrackets("Bench Press (barbell) ") == "Bench Press")
    #expect(ExerciseCatalog.withoutBrackets("Pull Up (Assisted)") == "Pull Up")
    #expect(ExerciseCatalog.withoutBrackets("Squat (Paused)") == "Squat")
    #expect(ExerciseCatalog.withoutBrackets("Pull Up") == "Pull Up")
    #expect(ExerciseCatalog.withoutBrackets("(Dumbbell)") == "(Dumbbell)")
  }
}
