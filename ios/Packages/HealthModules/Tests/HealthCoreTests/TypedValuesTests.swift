// Typed values saved as typed (docs/audit-save-failures-plan.md step 3,
// answer 4a): each expected value is the one typed. Every 3.25 days' due
// days are worked by hand in docs/decisions.md 2026-12-08 "The audit's save
// failures, step 3".
import Foundation
import Testing

@testable import HealthCore

@Suite struct TypedValuesTests {
  @Test func aSavedValueReadsBackInFull() {
    #expect(Format.asSaved(12.34) == "12.34")
    #expect(Format.asSaved(1.436) == "1.436")
    #expect(Format.asSaved(333.33) == "333.33")
    #expect(Format.asSaved(80.456) == "80.456")
    #expect(Format.asSaved(3.25) == "3.25")
    #expect(Format.asSaved(100) == "100")
    #expect(Format.asSaved(nil) == "")
    // Each form's text parses back to the number saved, so a save of an
    // unchanged form saves the same number.
    for x in [12.34, 1.436, 333.33, 80.456, 180.25, 3.25, 0.07, 1234.5, 22.555] {
      #expect(Format.parseDecimal(Format.asSaved(x)) == x, "\(x)")
    }
  }

  @Test func aSupplementWithCaloriesReadsBackPerDoseAsTyped() {
    // 1.23 kcal in a 1.43 g dose is stored per 100 g (86.0139…) and read
    // back per dose; the binary rounding of the way back isn't shown.
    let per100 = DoseLabel(weightG: 1.43, kcal: 1.23, protein: 0.37, carbs: 0, fat: 1.1, micros: []).per100
    let back = DoseLabel.of(
      kcal100: per100.kcal, protein100: per100.protein, carbs100: per100.carbs, fat100: per100.fat, micros: [], weightG: 1.43)
    #expect([back.kcal, back.protein, back.fat].map { Format.asSaved($0) } == ["1.23", "0.37", "1.1"])
  }

  @Test func everyXDaysIsKeptAsTypedAndCheckedAsTyped() {
    #expect(Routine.everyDays(typed: "3.25") == 3.25)
    #expect(Routine.everyDays(typed: "2,25") == 2.25)
    #expect(Routine.everyDays(typed: "3,5") == 3.5)
    #expect(Routine.everyDays(typed: "1.5") == 1.5)
    #expect(Routine.everyDays(typed: "60") == 60)
    // Refused, not rounded into range (1.46 used to become 1.5, 60.04 60).
    #expect(Routine.everyDays(typed: "1.46") == nil)
    #expect(Routine.everyDays(typed: "60.04") == nil)
  }

  @Test func everyThreeAndAQuarterDaysFromTheFirst() {
    let s = Schedule(id: "x", ref: .product("x"), everyDays: 3.25, startDay: "2026-11-01")
    let due = (0..<28).map { FoodDay.addDays("2026-11-01", $0) }.filter { Routine.isDue(s, day: $0) }
    #expect(
      due == [
        "2026-11-01", "2026-11-04", "2026-11-07", "2026-11-10", "2026-11-14", "2026-11-17", "2026-11-20", "2026-11-23",
        "2026-11-27",
      ])
  }

  /// Rounded for the eye, kept in full behind it (2026-12-08; ReadBack.swift).
  @Test func aSetsWeightShowsRoundedAndKeepsItsKilos() {
    #expect(SessionSets.rowWeightText(22.555) == "22,56")
    #expect(SessionSets.rowWeightText(22.5) == "22,5")
    #expect(SessionSets.rowWeightText(80) == "80")
    #expect(SessionSets.rowWeightText(1000.25) == "1000,25")
    // The grey number keeps two decimals, as ios/Fixtures/web-logic.json pins it.
    #expect(SessionSets.weightText(22.555) == "22,56")
    // ✓ fills an empty set with last time's weight, kept in full.
    let filled = SessionSets.fill(SetRow(id: "r"), SetHint(weightKg: 22.555, reps: 8, rir: 2))
    #expect(filled.weight == "22,56")
    #expect(filled.kg == 22.555)
    #expect(SessionSets.toSetInputs(["A"], ["A": [filled]]).map(\.weight_kg) == [22.555])
    // A saved set read back from the database.
    let saved = SetRow(reps: "8", kg: 22.555, isWarmup: false, rir: "2", done: true, doneAt: nil, id: "s")
    #expect(saved.weight == "22,56")
    #expect(saved.kg == 22.555)
  }

  @Test func theWatchsLoggedSetKeepsItsKilos() throws {
    let w = WatchWorkout(
      id: "w", templateId: nil, startedAt: Date(timeIntervalSince1970: 0), exerciseIds: ["A"],
      exercisesChangedAt: Date(timeIntervalSince1970: 0),
      sets: [WatchSet(exerciseId: "A", row: SetRow(id: "a1"), changedAt: Date(timeIntervalSince1970: 0))], removed: [:])
    let logged = try #require(
      WatchGym.logSet(
        w, SetPlace(exerciseId: "A", index: 0), draft: SetDraft(kg: 22.555, reps: 8), hint: nil, showRir: false,
        at: Date(timeIntervalSince1970: 60)))
    #expect(logged.sets[0].row.weight == "22,56")
    #expect(logged.sets[0].row.kg == 22.555)
    let merged = WatchGym.merge(w, logged)
    #expect(merged.sets[0].row.kg == 22.555)
    // Sent to the phone and back: the row still carries its kilos.
    let sent = try JSONDecoder().decode(SetRow.self, from: JSONEncoder().encode(merged.sets[0].row))
    #expect(sent.kg == 22.555)
    // From a Watch on an older build (no savedKg): read as shown.
    let old = try JSONDecoder().decode(
      SetRow.self, from: Data(#"{"reps":"8","weight":"22,5","isWarmup":false,"rir":"","done":true,"id":"a1"}"#.utf8))
    #expect(old.kg == 22.5)
  }

  @Test func aWeighInIsLoggedAndReadBackAsTyped() {
    #expect(WeighIn.tap(typed: "80,456", day: "2026-11-07", today: "2026-11-07", latest: nil) == .log(kg: 80.456, fromShown: false))
    #expect(Format.asSaved(80.456) == "80.456")
  }
}
