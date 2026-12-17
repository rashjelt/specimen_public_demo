// The paste box's offers and "Add pasted lines" (PasteReview.swift). A slip
// here puts a wrong number or source in a food with nothing on screen to
// show it.
import Foundation
import Testing

@testable import HealthCore

@Suite struct PasteReviewTests {
  @Test func aNewOfferReplacesTheLastOnesLinesAndTheUsersStay() {
    let fill = FoodTables.reviewOffer(
      "Iron 1 mg, Fineli\nmy line", previous: ["Iron 1 mg, Fineli"], lines: ["Iron 2 mg, Fineli"])
    #expect(fill.text == "my line\nIron 2 mg, Fineli")
    #expect(fill.added == ["Iron 2 mg, Fineli"])
    // An offered line the user edited is theirs now and stays.
    let fetch = FoodTables.reviewOffer(
      "Fat 31 g, Open Food Facts\nVitamin D 2 µg, Open Food Facts",
      previous: ["Fat 30 g, Open Food Facts", "Vitamin D 2 µg, Open Food Facts"], lines: ["Iron 2 mg, Fineli"])
    #expect(fetch.text == "Fat 31 g, Open Food Facts\nIron 2 mg, Fineli")
  }

  @Test func addingKeepsAnOfferedSourceUnlessALineIsEdited() {
    let offered = [
      "Calcium 630 mg, Open Food Facts": Micro(key: "calcium", name: "Calcium", unit: "mg", amount: 630, source: "openfoodfacts"),
      "Iron 2 mg, Open Food Facts": Micro(key: "iron", name: "Iron", unit: "mg", amount: 2, source: "openfoodfacts"),
    ]
    let text = "Fat 34 g\nSaturated fat 20 g\nCalcium 630 mg, Open Food Facts\nIron 1 mg, Open Food Facts"
    let current = [
      Micro(key: "calcium", name: "Calcium", unit: "mg", amount: 500, source: "fineli"),
      Micro(key: "zinc", name: "Zinc", unit: "mg", amount: 1, source: "fineli"),
    ]
    let r = FoodTables.addPasted(text, offered: offered, current: current)
    #expect(r.macros == [.fat: 34])
    // A typed "of which" value has no source here; the form saves it as entered.
    #expect(r.ofWhich == [Micro(key: "saturated_fat", name: "Saturated fat", unit: "g", amount: 20)])
    #expect(Set(r.micros.map { "\($0.key) \(FoodTables.plain($0.amount)) \($0.source ?? "")" }) == [
      "iron 1 entered", "zinc 1 fineli", "calcium 630 openfoodfacts",
    ])
    #expect(r.skipped.isEmpty)
  }

  // docs/ingredient-read-back-plan.md step 2: pasted values reach the
  // fields shown rounded (2026-12-08) and saved as pasted.
  @Test func caffeineWithCaloriesKeepsPastedDecimals() {
    let r = FoodTables.caffeineFoodPaste(
      "Energy 46.5 kcal\nCarbohydrate 10.875 g\nSugars 4.125 g\nFat 0.125 g\nCaffeine 32.5 mg\nVitamin B12 0.375 µg")
    #expect(r.fields.mapValues(\.text) == ["kcal": "46.5", "carbs": "10.88", "sugars": "4.13", "caffeine": "32.5"])
    #expect(r.fields.mapValues { $0.value($0.text) } == ["kcal": 46.5, "carbs": 10.875, "sugars": 4.125, "caffeine": 32.5])
    #expect(r.fat == 0.125)
    #expect(r.others.map(\.key) == ["vitamin_b12"])
    #expect(r.read == ["kcal", "carbs", "fat", "sugar", "caffeine", "vitamin b12"])
    #expect(r.label.skipped.isEmpty)
  }

  /// Answer 2a: a kJ-only energy line is a conversion, kept as whole kcal.
  @Test func aKilojouleOnlyLineStaysWholeKcal() {
    #expect(FoodTables.caffeineFoodPaste("Energy 1000 kJ").fields["kcal"]?.text == "239")
    #expect(FoodTables.macroLines("Energy 1000 kJ").fields[.kcal]?.text == "239")
  }

  @Test func aSupplementsPastedMacroLinesKeepTheirDecimals() {
    let r = FoodTables.macroLines("Fat 0.125 g\nProtein 0.0625 g\nOmega-3 0.6 g")
    #expect(r.fields.mapValues(\.text) == [.fat: "0.13", .protein: "0.06"])
    #expect(r.fields.mapValues { $0.value($0.text) } == [.fat: 0.125, .protein: 0.0625])
    #expect(r.taken == 2)
    #expect(r.rest == ["Omega-3 0.6 g"])
  }

  // Step 3 (answer 1a): label lines shown rounded (2026-12-08) still save
  // the stored amounts when left alone.
  @Test func labelLinesReadBackTheStoredAmounts() {
    let list = [Micros.make("Omega-3", 0.00125, "g")!, Micros.make("Calcium", 1200, "mg")!, Micros.make("Vitamin D", 10, "µg")!]
    let label = LabelReadBack(list)
    #expect(label.text.contains("0,0013 g"))
    // Read back in the catalogue's order.
    let back = Dictionary(uniqueKeysWithValues: Micros.parseMicroText(label.saving(label.text)).micros.map { ($0.key, $0.amount) })
    #expect(back == Dictionary(uniqueKeysWithValues: list.map { ($0.key, $0.amount) }))
    #expect(Set(list.map(\.amount)) == [0.00125, 1200, 10])
  }

  @Test func aDoseWorkedBackFromPer100ShowsNoNoise() {
    let per100 = Micros.make("Omega-3", 0.6 / 1.43 * 100, "g")!
    let dose = DoseLabel.of(kcal100: 0, protein100: 0, carbs100: 0, fat100: 0, micros: [per100], weightG: 1.43)
    let label = LabelReadBack(dose.micros)
    #expect(label.text == "Omega-3 0,6 g")
    #expect(Micros.parseMicroText(label.saving(label.text)).micros.map(\.amount) == [0.6])
  }
}
