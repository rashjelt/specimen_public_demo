// The ingredient form's fields and "of which" sources (IngredientFields.swift).
// A field shown rounded must save its stored number and keep an Open Food
// Facts value's source when left alone, or an unchanged save changes them
// with nothing on screen to show it (docs/ingredient-read-back-plan.md
// step 1; rounded for the eye 2026-12-08, the user's 0.6452 → "0.65").
import Foundation
import Testing

@testable import HealthCore

@Suite struct IngredientFieldsTests {
  /// Open Food Facts' 0.645161290322581 g, as the fetch keeps it (4
  /// significant digits).
  static let off = Double(OpenFoodFacts.cleaned(0.645161290322581)!)!

  static let saved = [Micro(key: "sugars", name: "Sugars", unit: "g", amount: off, source: "openfoodfacts")]

  static func texts(_ backs: [String: ReadBack]) -> [String: String] { backs.mapValues(\.text) }

  @Test func aSavedValueShowsRounded() {
    #expect(Self.off == 0.6452)
    let p = Per100(kcal: 387, protein: 6.25, carbs: 80.125, fat: Self.off, fiber: nil)
    #expect(Self.texts(IngredientFields.fields(p)) == ["kcal": "387", "protein": "6.25", "carbs": "80.13", "fat": "0.65", "fiber": ""])
    #expect(Self.texts(IngredientFields.ofWhichFields(Self.saved))["sugars"] == "0.65")
    #expect(Set(Self.texts(IngredientFields.fields(nil)).values) == [""])
  }

  @Test func anUnchangedSaveKeepsTheNumberAndItsSource() {
    let p = Per100(kcal: 387, protein: 6.25, carbs: 80.125, fat: Self.off, fiber: nil)
    let fields = IngredientFields.fields(p)
    #expect(fields["fat"]!.value("0.65") == 0.6452)
    #expect(fields["carbs"]!.value("80.13") == 80.125)
    let backs = IngredientFields.ofWhichFields(Self.saved)
    let out = IngredientFields.ofWhichMicros(Self.texts(backs), backs: backs, filled: [:], saved: Self.saved)
    #expect(out.map(\.amount) == [0.6452])
    #expect(out.map(\.source) == ["openfoodfacts"])
  }

  @Test func aRetypedValueIsEntered() {
    let backs = IngredientFields.ofWhichFields(Self.saved)
    var texts = Self.texts(backs)
    texts["sugars"] = "0,7"
    let out = IngredientFields.ofWhichMicros(texts, backs: backs, filled: [:], saved: Self.saved)
    #expect(out.map(\.amount) == [0.7])
    #expect(out.map(\.source) == [FoodTables.entered])
  }

  @Test func aFillLeftAsItWasKeepsTheFillsSourceAndNumber() {
    // A fetch's 0.6452 shown "0.65" and left alone.
    let texts = ["sugars": "0.65", "saturated_fat": ""]
    let out = IngredientFields.ofWhichMicros(
      texts, backs: ["sugars": ReadBack(0.6452)], filled: ["sugars": ("0.65", "openfoodfacts")], saved: [])
    #expect(out.map(\.key) == ["sugars"])
    #expect(out.map(\.amount) == [0.6452])
    #expect(out.map(\.source) == ["openfoodfacts"])
  }
}
