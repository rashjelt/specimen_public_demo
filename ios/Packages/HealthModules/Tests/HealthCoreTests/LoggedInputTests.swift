import Foundation
import Testing

@testable import HealthCore

/// What is typed is saved as entered (2026-11-11): label lines left to fix,
/// decimals the server keeps, RIR 0–5.
@Suite struct LoggedInputTests {
  @Test func aLabelLineWithoutAUnitIsReadOnlyAsGrams() {
    let r = Micros.parseLabelText("Protein 12\nSugars 3\nSalt 0,8\nLutein 5\nVitamin D 400\nVitamin C 15%\nIron 2 mg")
    #expect(r.macros == [.protein: 12])
    #expect(r.micros.map(\.key) == ["sugars", "sodium", "iron"])
    #expect(r.skipped == ["Lutein 5", "Vitamin D 400", "Vitamin C 15%"])
    #expect(r.twice.isEmpty)
  }

  @Test func aNutrientListedTwiceIsNotSummed() {
    let r = Micros.parseLabelText("Vitamin D 10 µg\nZinc 5 mg\nmystery\nD3 400 IU\nLycopene 1 mg\nLycopene 200 µg")
    #expect(r.micros.map(\.key) == ["zinc"])
    #expect(r.skipped == ["Vitamin D 10 µg", "mystery", "D3 400 IU", "Lycopene 1 mg", "Lycopene 200 µg"])
    #expect(r.twice == ["Vitamin D 10 µg", "D3 400 IU", "Lycopene 1 mg", "Lycopene 200 µg"])
    let s = Micros.parseMicroText("Energy 9 kcal\nIron 2 mg\nRauta 3 mg")
    #expect(s.micros.isEmpty && s.skipped == ["Energy 9 kcal", "Iron 2 mg", "Rauta 3 mg"] && s.twice == ["Iron 2 mg", "Rauta 3 mg"])
  }

  @Test func abvTakesTwoDecimalsStrengthThree() {
    #expect(LoggedInput.abvError(4.75) == nil)
    #expect(LoggedInput.abvError(4.7) == nil && LoggedInput.abvError(nil) == nil && LoggedInput.abvError(100) == nil)
    #expect(LoggedInput.abvError(4.755) == "ABV: at most 2 decimals")
    #expect(LoggedInput.strengthError(0.125) == nil && LoggedInput.strengthError(99_999.999) == nil)
    #expect(LoggedInput.strengthError(0.1255) == "Strength: at most 3 decimals")
    #expect(LoggedInput.strengthError(Format.parseDecimal("1,0005")) == "Strength: at most 3 decimals")
  }

  @Test func aDoseAndADoseWeightTakeTwoDecimals() {
    #expect(LoggedInput.doseError(1.25) == nil && LoggedInput.doseError(nil) == nil && LoggedInput.doseError(9_999.99) == nil)
    #expect(LoggedInput.doseError(1.255) == "Dose: at most 2 decimals")
    #expect(LoggedInput.doseWeightError(1.43) == nil && LoggedInput.doseWeightError(Format.parseDecimal("0,07")) == nil)
    #expect(LoggedInput.doseWeightError(1.436) == "One dose: at most 2 decimals")
  }

  // Food amounts are kept as typed (docs/audit-save-failures-plan.md step 3):
  // HealthDataTests' SubstanceTests check the saves; a dose's weight stays
  // the per-100 table's serving.
  @Test func aSupplementsDoseWeightIsItsServing() {
    #expect(DoseLabel(weightG: 1.43, kcal: 10, protein: 0, carbs: 0, fat: 1, micros: []).per100.serving == 1.43)
  }

  @Test func aStrengthReadsBackAsTyped() {
    #expect(LoggedInput.strengthText(0.125) == "0.125")
    #expect(LoggedInput.strengthText(25) == "25")
    #expect(Format.parseDecimal(LoggedInput.strengthText(1000.5)) == 1000.5)
  }

  @Test func rirIsZeroToFive() {
    #expect(LoggedInput.rirError(nil) == nil && LoggedInput.rirError(0) == nil && LoggedInput.rirError(5) == nil)
    #expect(LoggedInput.rirError(6) == "RIR must be between 0 and 5")
    #expect(LoggedInput.rirError(-1) == "RIR must be between 0 and 5")
    // ✓ fills last time's RIR (the server holds 0–5), else 2.
    #expect(SessionSets.rirHint(nil) == 2 && LoggedInput.rirError(SessionSets.rirHint(LastSet(reps: 8, weightKg: 60, rir: 5))) == nil)
  }
}
