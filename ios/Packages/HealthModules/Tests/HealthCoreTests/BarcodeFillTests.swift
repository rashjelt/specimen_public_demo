// A new scan or × takes back what the previous fetch filled (the barcode
// audit, 2026-11-16). A slip keeps another product's values in the form, or
// wipes something the user typed, and the form looks like any other.
import Testing

@testable import HealthCore

@Suite struct BarcodeFillTests {
  static func m(_ key: String, _ amount: Double, _ source: String, unit: String = "mg") -> Micro {
    Micro(key: key, name: key.capitalized, unit: unit, amount: amount, source: source)
  }

  static let before = BarcodeFill.Form(
    texts: ["name": "", "brand": "", "unit": "g", "kcal": "", "fat": "3", "of:sugars": ""],
    micros: [m("iron", 2, "fineli:1"), m("zinc", 1, "entered")], paste: "Vitamin C 5 mg")

  static let after = BarcodeFill.Form(
    texts: ["name": "Oat drink", "brand": "Oatly", "unit": "ml", "kcal": "45", "fat": "3", "of:sugars": "4"],
    micros: [m("iron", 0.5, "openfoodfacts"), m("zinc", 1, "entered"), m("calcium", 120, "openfoodfacts")],
    paste: "Vitamin C 5 mg\nIodine 22.5 µg, Open Food Facts")

  @Test func recordsWhatTheFetchChanged() {
    let f = BarcodeFill(before: Self.before, after: Self.after)
    #expect(Set(f.texts.keys) == ["name", "brand", "unit", "kcal", "of:sugars"])
    #expect(f.texts["unit"] == .init(from: "g", to: "ml"))
    #expect(f.micros == [Self.m("iron", 0.5, "openfoodfacts"), Self.m("calcium", 120, "openfoodfacts")])
    #expect(f.replaced == [Self.m("iron", 2, "fineli:1")])
    #expect(f.offered == ["Iodine 22.5 µg, Open Food Facts"])
    #expect(!f.isEmpty)
    #expect(BarcodeFill(before: Self.before, after: Self.before).isEmpty)
  }

  @Test func takesBackOnlyWhatIsStillAsFetched() {
    let f = BarcodeFill(before: Self.before, after: Self.after)
    var now = Self.after
    // The user changed the kcal and the brand, and typed calcium.
    now.texts["kcal"] = "47"
    now.texts["brand"] = "Oatly Barista"
    now.micros[2] = Self.m("calcium", 100, "entered")
    now.paste += "\nMagnesium 10 mg"
    let back = f.takenBack(from: now)
    #expect(back.texts == ["name": "", "brand": "Oatly Barista", "unit": "g", "kcal": "47", "fat": "3", "of:sugars": ""])
    // The fetched iron goes and the table's comes back; the typed calcium stays.
    #expect(Set(back.micros) == [Self.m("iron", 2, "fineli:1"), Self.m("zinc", 1, "entered"), Self.m("calcium", 100, "entered")])
    #expect(back.paste == "Vitamin C 5 mg\nMagnesium 10 mg")
  }

  @Test func untouchedItIsTheFormBefore() {
    let back = BarcodeFill(before: Self.before, after: Self.after).takenBack(from: Self.after)
    #expect(back.texts == Self.before.texts)
    #expect(Set(back.micros) == Set(Self.before.micros))
    #expect(back.paste == Self.before.paste)
  }

  @Test func aReplacedValueStaysAwayWhenTheNutrientHasAnotherValue() {
    let f = BarcodeFill(before: Self.before, after: Self.after)
    var now = Self.after
    now.micros[0] = Self.m("iron", 3, "entered")
    #expect(f.takenBack(from: now).micros.filter { $0.key == "iron" } == [Self.m("iron", 3, "entered")])
  }

  @Test func aPasteBoxWithNoOfferIsLeftAsTyped() {
    var after = Self.before
    after.texts["kcal"] = "45"
    let f = BarcodeFill(before: Self.before, after: after)
    var now = after
    now.paste = "Vitamin C 5 mg\n\n  Zinc 1 mg  "
    #expect(f.takenBack(from: now).paste == now.paste)
  }
}
