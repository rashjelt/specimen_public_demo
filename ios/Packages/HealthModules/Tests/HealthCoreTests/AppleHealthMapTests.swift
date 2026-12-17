// Apple Health step 1: what a reading or a food log becomes in Apple
// Health (types, units, exact amounts, sync identifiers) and the ledger's
// changes (new, edited, emptied, gone).
import Foundation
import Testing

@testable import HealthCore

private let at = Date(timeIntervalSince1970: 1_794_000_000)

private func value(_ r: AppleHealthRecord, _ name: String) -> Double? {
  r.samples.first { $0.type == "HKQuantityTypeIdentifier\(name)" }?.value
}

@Suite struct AppleHealthMapTests {
  @Test func everyMappedNutrientIsInTheCatalogueWithItsUnit() {
    let defs = Dictionary(uniqueKeysWithValues: Micros.defs.map { ($0.key, $0) })
    for (key, target) in AppleHealthMap.micros {
      let def = defs[key]
      #expect(def != nil, "\(key) not in Micros.defs")
      #expect(def?.unit == target.unit, "\(key): \(target.unit) vs \(def?.unit ?? "-")")
      #expect(target.type.hasPrefix("HKQuantityTypeIdentifierDietary"))
    }
    // No Apple Health type: never written.
    for key in ["trans_fat", "starch", "salt", "fluoride", "omega3", "nicotine"] { #expect(AppleHealthMap.micros[key] == nil) }
    #expect(AppleHealthMap.micros["vitamin_d"]?.hkUnit == "mcg")
    #expect(AppleHealthMap.allTypes.count == Set(AppleHealthMap.allTypes).count)
  }

  @Test func foodSumsTheExactAmountsNeverRounded() {
    let oats = AppleHealthMap.Item(
      grams: 37.3, per100: Per100(kcal: 371, protein: 13.1, carbs: 59.7, fat: 7.2, fiber: 10.1),
      micros100: [Micro(key: "iron", name: "Iron", unit: "mg", amount: 4.27), Micro(key: "salt", name: "Salt", unit: "g", amount: 0.1)])
    let milk = AppleHealthMap.Item(
      grams: 213, per100: Per100(kcal: 38, protein: 3.4, carbs: 4.9, fat: 0.5, fiber: nil),
      micros100: [
        Micro(key: "calcium", name: "Calcium", unit: "g", amount: 0.12),
        Micro(key: "vitamin_d", name: "Vitamin D", unit: "IU", amount: 40),
        Micro(key: "x_choline_mg", name: "Choline", unit: "mg", amount: 15),
      ])
    let r = AppleHealthMap.food(id: "e1", name: "Porridge", at: at, updatedMs: 5, items: [oats, milk])
    let a: Double = 37.3 / 100
    let b: Double = 213.0 / 100
    let kcal: Double = 371 * a + 38 * b
    let protein: Double = 13.1 * a + 3.4 * b
    #expect(value(r, "DietaryEnergyConsumed") == kcal)
    #expect(value(r, "DietaryProtein") == protein)
    #expect(value(r, "DietaryFiber") == 10.1 * a)
    #expect(value(r, "DietaryIron") == 4.27 * a)
    // g → mg and IU → µg, converted, not rounded.
    let calcium: Double = 0.12 * b * 1000
    let vitaminD: Double = 40 * b / 40
    #expect(value(r, "DietaryCalcium") == calcium)
    #expect(value(r, "DietaryVitaminD") == vitaminD)
    // Salt and a nutrient outside the catalogue have no type.
    #expect(r.samples.count == 8)
    #expect(r.foodName == "Porridge")
    #expect(r.samples.allSatisfy { $0.syncId.hasPrefix("keho.food.e1.") })
    #expect(r.samples.first { $0.type.hasSuffix("Protein") }?.syncId == "keho.food.e1.DietaryProtein")
  }

  @Test func zerosAreLeftOut() {
    let coffee = AppleHealthMap.Item(
      grams: 200, per100: Per100(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: 0),
      micros100: [Micro(key: "caffeine", name: "Caffeine", unit: "mg", amount: 40)])
    let r = AppleHealthMap.food(id: "c", name: "Coffee", at: at, updatedMs: 1, items: [coffee])
    #expect(r.samples.map(\.type) == ["HKQuantityTypeIdentifierDietaryCaffeine"])
    #expect(r.samples.first?.value == 80)
  }

  @Test func intakeIsContentTimesDose() {
    let r = AppleHealthMap.intake(
      id: "d1", name: "Vitamin D", at: at, updatedMs: 1, dose: 2,
      content: [Micro(key: "vitamin_d", name: "Vitamin D", unit: "µg", amount: 50), Micro(key: "nicotine", name: "Nicotine", unit: "mg", amount: 4)])
    #expect(r.samples.map(\.value) == [100])
    #expect(r.key == "intake:d1")
  }

  @Test func bloodPressureIsACorrelationWithThePulseBeside() {
    let r = AppleHealthMap.bloodPressure(id: "b1", at: at, updatedMs: 9, systolic: 121, diastolic: 79, pulse: 61)
    #expect(r.samples.map(\.value) == [121, 79, 61])
    #expect(r.samples.map(\.unit) == ["mmHg", "mmHg", "count/min"])
    #expect(r.correlationSyncId == "keho.bp.b1.correlation")
    #expect(r.written.count == 4)
    #expect(r.written["keho.bp.b1.correlation"] == AppleHealthMap.bloodPressureCorrelation)
    let noPulse = AppleHealthMap.bloodPressure(id: "b1", at: at, updatedMs: 9, systolic: 121, diastolic: 79, pulse: nil)
    #expect(noPulse.samples.count == 2)
    #expect(noPulse.fingerprint != r.fingerprint)
  }
}

@Suite struct AppleHealthLedgerTests {
  private func entry(_ r: AppleHealthRecord, version: Int64) -> AppleHealthLedgerEntry {
    AppleHealthLedgerEntry(key: r.key, version: version, fingerprint: r.fingerprint, written: r.written)
  }

  @Test func newRecordsAreWrittenAtTheirLastChangeNewestFirst() {
    let old = AppleHealthMap.bloodPressure(id: "a", at: at, updatedMs: 100, systolic: 120, diastolic: 80, pulse: nil)
    let new = AppleHealthMap.bloodPressure(id: "b", at: at.addingTimeInterval(60), updatedMs: 200, systolic: 130, diastolic: 85, pulse: nil)
    let changes = AppleHealthLedger.changes(wanted: [old, new], ledger: [:])
    #expect(changes == [.write(new, version: 200, remove: [:]), .write(old, version: 100, remove: [:])])
  }

  @Test func anUnchangedRecordIsNotSentAgain() {
    let r = AppleHealthMap.bloodPressure(id: "a", at: at, updatedMs: 100, systolic: 120, diastolic: 80, pulse: 60)
    #expect(AppleHealthLedger.changes(wanted: [r], ledger: [r.key: entry(r, version: 100)]).isEmpty)
  }

  @Test func anEditReplacesWithAHigherVersionAndRemovesWhatItLost() {
    let before = AppleHealthMap.bloodPressure(id: "a", at: at, updatedMs: 100, systolic: 120, diastolic: 80, pulse: 60)
    let after = AppleHealthMap.bloodPressure(id: "a", at: at, updatedMs: 300, systolic: 125, diastolic: 80, pulse: nil)
    let changes = AppleHealthLedger.changes(wanted: [after], ledger: [before.key: entry(before, version: 100)])
    #expect(changes == [.write(after, version: 300, remove: ["keho.bp.a.HeartRate": AppleHealthMap.heartRate])])
    // A change the row's time doesn't show (a label fixed on an older
    // ingredient): still one above the last version.
    let same = AppleHealthMap.bloodPressure(id: "a", at: at, updatedMs: 100, systolic: 119, diastolic: 80, pulse: 60)
    #expect(AppleHealthLedger.changes(wanted: [same], ledger: [before.key: entry(before, version: 100)]).first
      == .write(same, version: 101, remove: [:]))
  }

  @Test func goneOrEmptiedRecordsAreDeleted() {
    let bp = AppleHealthMap.bloodPressure(id: "a", at: at, updatedMs: 100, systolic: 120, diastolic: 80, pulse: nil)
    let food = AppleHealthMap.food(
      id: "e", name: "Water", at: at, updatedMs: 1,
      items: [.init(grams: 300, per100: Per100(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: nil), micros100: [])])
    let ledger = [bp.key: entry(bp, version: 100), "food:e": AppleHealthLedgerEntry(key: "food:e", version: 1, fingerprint: "x", written: ["s": "t"])]
    let changes = AppleHealthLedger.changes(wanted: [food], ledger: ledger)
    #expect(changes == [.delete(key: "bp:a", written: bp.written), .delete(key: "food:e", written: ["s": "t"])])
  }
}
