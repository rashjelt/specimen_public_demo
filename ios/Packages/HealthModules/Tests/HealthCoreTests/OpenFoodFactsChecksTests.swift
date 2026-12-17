// The barcode audit's fixes (2026-11-16): the new fields read, a fetch's
// numbers cleaned, UPC-E expanded, the
// energy check, the food tables' "close to the label". A slip here fills a
// number no label printed or looks up the
// wrong product, with nothing on screen to show it. Every product invented.
import Foundation
import Testing

@testable import HealthCore

@Suite struct OpenFoodFactsChecksTests {
  @Test func readsPer100ml() throws {
    let json = #"{"product_name":"Oat drink","nutrition_data_per":"100ml","nutriments":{"fat_100g":1.5}}"#
    let data = Data(#"{"code":"0","status":1,"product":\#(json)}"#.utf8)
    let p = try #require(try OpenFoodFacts.read(status: 200, data: data))
    #expect(p.perMl)
    let g = Data(#"{"code":"0","status":1,"product":{"nutrition_data_per":"100g"}}"#.utf8)
    #expect(try OpenFoodFacts.read(status: 200, data: g)?.perMl == false)
    #expect(OpenFoodFacts.fields.contains("nutrition_data_per") && !OpenFoodFacts.fields.contains("lang"))
  }

  /// English only (2026-11-16): the English name, else the product's own
  /// name as it comes (any language, the user can edit it).
  @Test func theNameIsEnglishElseTheProductsOwn() {
    #expect(OFFProduct(name: "Haferdrink", nameFi: "Kaurajuoma", nameEn: " Oat drink ").title == "Oat drink")
    #expect(OFFProduct(name: "Kaurajuoma", nameEn: " ").title == "Kaurajuoma")
    #expect(OFFProduct(name: "Havredryck").title == "Havredryck")
    // Only the Finnish field has a name: that one.
    #expect(OFFProduct(name: " ", nameFi: "Kaurajuoma").title == "Kaurajuoma")
    #expect(OFFProduct().title == nil)
  }

  @Test func aFetchsNumbersKeepFourSignificantDigits() {
    func clean(_ s: String) -> String {
      NSDecimalNumber(decimal: OpenFoodFacts.clean(Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))!)).stringValue
    }
    #expect(clean("8.19999980926514") == "8.2")
    #expect(clean("356.299987792969") == "356.3")
    #expect(clean("242.857142857143") == "242.9")
    #expect(clean("38.7096774193548") == "38.71")
    #expect(clean("0.645161290322581") == "0.6452")
    #expect(clean("2312") == "2312")
    #expect(clean("22.5") == "22.5")
    // Never the integer part, and half away from zero.
    #expect(clean("12345.678") == "12346")
    #expect(clean("1.0005") == "1.001")
    #expect(clean("0") == "0")
    // Sodium from the salt as fetched, then cleaned.
    #expect(OpenFoodFacts.cleaned(1.3775, factor: 400) == "551")
    #expect(OpenFoodFacts.cleaned(1.1, factor: 400) == "440")
    #expect(OpenFoodFacts.cleaned(0.14, factor: 400) == "56")
    #expect(OpenFoodFacts.cleaned(Double(Float(0.14)), factor: 400) == "56")
    #expect(OpenFoodFacts.cleaned(-1) == nil)
  }

  @Test func theLinesAndTheirValuesAreTheCleanedNumber() throws {
    let p = OFFProduct(nutriments: [
      "energy-kcal": 356.299987792969, "fat": 8.19999980926514, "carbohydrates": 38.7096774193548, "proteins": 0.645161290322581,
      "salt": 1.3775, "vitamin-d": 0.0000225, "iron": 0.00000001,
    ])
    let lines = OpenFoodFacts.labelValues(p) + OpenFoodFacts.otherValues(p)
    #expect(lines.map(\.line) == [
      "Energy 356.3 kcal, Open Food Facts", "Fat 8.2 g, Open Food Facts", "Carbohydrates 38.71 g, Open Food Facts",
      "Protein 0.6452 g, Open Food Facts", "Sodium 551 mg, Open Food Facts", "Vitamin D 22.5 µg, Open Food Facts",
    ])
    #expect(lines[0].value == .macro(.kcal, 356.3))
    #expect(lines[1].value == .macro(.fat, 8.2))
    guard case .micro(let na) = lines[4].value else { Issue.record("sodium"); return }
    #expect(na.amount == 551 && na.unit == "mg")
    guard case .micro(let d) = lines[5].value else { Issue.record("vitamin D"); return }
    #expect(d.amount == 22.5)
  }

  @Test func upcEIsExpandedToTheUPCAWithTheSameCheckDigit() {
    // GS1's four cases by the last of the six digits.
    #expect(OpenFoodFacts.upcEToEAN13("04252614") == "0042100005264")
    #expect(OpenFoodFacts.upcEToEAN13("01234531") == "0012300000451")
    #expect(OpenFoodFacts.upcEToEAN13("01234543") == "0012340000053")
    #expect(OpenFoodFacts.upcEToEAN13("01234565") == "0012345000065")
    for e in ["04252614", "01234531", "01234543", "01234565"] {
      let a = OpenFoodFacts.upcEToEAN13(e)!.dropFirst().compactMap(\.wholeNumberValue)
      #expect(OpenFoodFacts.checkDigit(Array(a.dropLast())) == a.last && a.last == e.last?.wholeNumberValue)
    }
    // A wrong check digit, an EAN-8 (number system 6), not 8 digits.
    #expect(OpenFoodFacts.upcEToEAN13("04252615") == nil)
    #expect(OpenFoodFacts.upcEToEAN13("64123456") == nil)
    #expect(OpenFoodFacts.upcEToEAN13("0425261") == nil)
    // An EAN-13's own check digit by the same rule.
    #expect(OpenFoodFacts.checkDigit([4, 0, 0, 6, 3, 8, 1, 3, 3, 3, 9, 3]) == 1)
  }

  @Test func energyThatDoesntAddUpIsFlagged() {
    // 9 × 15 + 4 × 40 + 4 × 12 = 343 against 288: 55 kcal, 19 %.
    #expect(OpenFoodFacts.energyCheck(kcal: 288, fat: 15, carbs: 40, protein: 12, fibre: nil)
      == "Energy doesn't add up: 288 kcal, the fat, carbs, fibre and protein give 343 kcal. Check the pack.")
    // Within 10 %, or within 20 kcal.
    #expect(OpenFoodFacts.energyCheck(kcal: 330, fat: 15, carbs: 40, protein: 12, fibre: nil) == nil)
    #expect(OpenFoodFacts.energyCheck(kcal: 20, fat: 0, carbs: 9, protein: 0, fibre: 0) == nil)
    // Fibre 2 kcal a gram; polyols 2.4 within the carbs.
    #expect(OpenFoodFacts.energyCheck(kcal: 343, fat: 15, carbs: 40, protein: 12, fibre: 10) == nil)
    #expect(OpenFoodFacts.energyCheck(kcal: 311, fat: 15, carbs: 40, protein: 12, fibre: nil, polyols: 20) == nil)
    #expect(OpenFoodFacts.energyCheck(kcal: 343, fat: 15, carbs: 40, protein: 12, fibre: nil, polyols: 40) != nil)
    // Alcohol, or a missing field: no line.
    #expect(OpenFoodFacts.energyCheck(kcal: 288, fat: 15, carbs: 40, protein: 12, fibre: nil, alcohol: 5) == nil)
    #expect(OpenFoodFacts.energyCheck(kcal: 288, fat: 15, carbs: 40, protein: nil, fibre: nil) == nil)
  }

  @Test func missingRequiredFields() {
    #expect(OpenFoodFacts.missing([.carbs, .protein, .fat]) == "Missing: protein, carbs.")
    #expect(OpenFoodFacts.missing([.kcal]) == "Missing: kcal.")
    #expect(OpenFoodFacts.missing([.fat, .fiber]) == nil)
  }

  @Test func aFoodCloseToTheLabelSaysSo() {
    let food = TableFood(
      table: .fineli, code: "1", nameEn: "Oats",
      values: ["Energy kcal": 362, "Total Fat g": 6, "Carbohydrates g": 60, "Protein g": 12])
    let form: [MacroKey: Double] = [.kcal: 360, .fat: 7, .carbs: 59, .protein: 12]
    #expect(FoodTables.rowLine(food, form: form, table: true) == "362 kcal, F 6, C 60, P 12 per 100 g, Fineli, close to the label")
    #expect(FoodTables.rowLine(food, form: form, table: false) == "362 kcal, F 6, C 60, P 12 per 100 g, close to the label")
    #expect(FoodTables.rowLine(food, form: [.kcal: 200], table: true) == "362 kcal, F 6, C 60, P 12 per 100 g, Fineli")
    #expect(FoodTables.rowLine(food, form: [:], table: false) == "362 kcal, F 6, C 60, P 12 per 100 g")
  }
}
