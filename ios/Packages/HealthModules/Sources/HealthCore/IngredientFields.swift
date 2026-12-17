// The ingredient form's fields from a saved ingredient, and the sources of
// its "of which" values on save (IngredientFormView.swift). Tested in
// IngredientFieldsTests: a field shown rounded must still save its stored
// number, and keep an Open Food Facts value's source, when left alone, or
// the save changes them with nothing on screen to show it
// (docs/ingredient-read-back-plan.md; rounded for the eye 2026-12-08).
import Foundation

public enum IngredientFields {
  /// kcal, protein, carbs, fat and fiber per 100, keyed by `MacroKey`'s raw
  /// value; empty for a new ingredient and for no fiber.
  public static func fields(_ p: Per100?) -> [String: ReadBack] {
    [
      "kcal": ReadBack(p?.kcal), "protein": ReadBack(p?.protein), "carbs": ReadBack(p?.carbs), "fat": ReadBack(p?.fat),
      "fiber": ReadBack(p?.fiber),
    ]
  }

  /// The four "of which" fields (saturated, mono, poly, sugars), in grams.
  public static func ofWhichFields(_ micros: [Micro]) -> [String: ReadBack] {
    Dictionary(uniqueKeysWithValues: Micros.ofWhichKeys.map { k in (k, ReadBack(Micros.amount(micros, k))) })
  }

  /// The "of which" values to save, each with its source: one a fill or
  /// fetch put in and left as it was keeps the fill's; one saved before and
  /// left at its number keeps its own; anything typed or pasted is
  /// "entered". A field left as shown saves the number behind it (`backs`).
  /// An empty or unreadable field saves nothing.
  public static func ofWhichMicros(
    _ texts: [String: String], backs: [String: ReadBack], filled: [String: (text: String, source: String)], saved: [Micro]
  ) -> [Micro] {
    Micros.ofWhichKeys.compactMap { k -> Micro? in
      let t = (texts[k] ?? "").trimmingCharacters(in: .whitespaces)
      guard !t.isEmpty, let x = backs[k]?.value(t) ?? Format.parseDecimal(t), var m = Micros.make(k, x, "g") else { return nil }
      if let f = filled[k], f.text == texts[k] {
        m.source = f.source
      } else if let was = saved.first(where: { $0.key == k }), was.amount == m.amount {
        m.source = was.source
      } else {
        m.source = FoodTables.entered
      }
      return m
    }
  }
}
