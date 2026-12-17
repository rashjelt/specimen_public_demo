// Open Food Facts (Food plan step 3): the answer read, grams converted, the
// ingredient list matched. A slip here fills a wrong number or links a wrong
// food with nothing on screen to show it. Every product is invented.
import Foundation
import Testing

@testable import HealthCore

@Suite struct OpenFoodFactsTests {
  static func answer(_ product: String, status: Int = 1) -> Data {
    Data(#"{"code":"00000000","status":\#(status),"product":\#(product)}"#.utf8)
  }

  @Test func readsAFoundProductAndOnlyItsPer100Values() throws {
    let json = #"""
      {"product_name":"Test bar","product_name_fi":"Testipatukka","product_name_en":" Test bar ","brands":"Testbrand, Other",
       "nutriments":{"fat_100g":6.5,"fat_serving":2,"fat_unit":"g","vitamin-d_100g":7.5e-7,"energy-kcal_100g":362},
       "ingredients":[{"id":"en:sugar","text":"sokeri","percent":45,"percent_estimate":45},{"id":"en:water","text":"vesi"}],
       "ingredients_text_fi":"sokeri, vesi","categories_tags":["en:snacks","en:bars"]}
      """#
    let p = try #require(try OpenFoodFacts.read(status: 200, data: Self.answer(json)))
    #expect(p.title == "Test bar")
    #expect(p.nutriments == ["fat": 6.5, "vitamin-d": 7.5e-7, "energy-kcal": 362])
    #expect(p.ingredients == [OFFIngredient(id: "en:sugar", text: "sokeri", percent: 45), OFFIngredient(id: "en:water", text: "vesi")])
    #expect(p.categories == ["en:snacks", "en:bars"])
    #expect(p.brand == "Testbrand")
    #expect(OFFProduct(name: "Bar", nameFi: " ").title == "Bar")
    #expect(OpenFoodFacts.firstBrand(" , Other") == nil)
    #expect(OpenFoodFacts.firstBrand("Solo") == "Solo")
  }

  @Test func notFoundAndBadAnswers() throws {
    #expect(try OpenFoodFacts.read(status: 404, data: Data(#"{"status":0,"status_verbose":"product not found"}"#.utf8)) == nil)
    #expect(try OpenFoodFacts.read(status: 404, data: Data("Not found".utf8)) == nil)
    #expect(try OpenFoodFacts.read(status: 200, data: Self.answer("{}", status: 0)) == nil)
    #expect(throws: OpenFoodFacts.BadAnswer.self) { try OpenFoodFacts.read(status: 503, data: Data()) }
    #expect(throws: OpenFoodFacts.BadAnswer.self) { try OpenFoodFacts.read(status: 200, data: Data("<html>".utf8)) }
  }

  @Test func gramsConvertInDecimal() {
    #expect(OpenFoodFacts.fromGrams(0.00002, to: "µg") == "20")
    #expect(OpenFoodFacts.fromGrams(7.5e-7, to: "µg") == "0.75")
    #expect(OpenFoodFacts.fromGrams(0.0021, to: "mg") == "2.1")
    #expect(OpenFoodFacts.fromGrams(0.12, to: "mg") == "120")
    #expect(OpenFoodFacts.fromGrams(6.5, to: "g") == "6.5")
    #expect(OpenFoodFacts.fromGrams(-1, to: "g") == nil)
    #expect(OpenFoodFacts.fromGrams(.nan, to: "g") == nil)
  }

  @Test func labelValuesGoThroughTheLabelReader() throws {
    let p = OFFProduct(nutriments: [
      "energy-kcal": 362, "energy-kj": 1515, "fat": 6.5, "saturated-fat": 1.2, "carbohydrates": 60, "sugars": 21.5, "fiber": 0,
      "proteins": 12, "salt": 1.2, "sodium": 0.48,
    ])
    let lines = OpenFoodFacts.labelValues(p)
    #expect(lines.map(\.line) == [
      "Energy 362 kcal, Open Food Facts", "Fat 6.5 g, Open Food Facts", "Saturated fat 1.2 g, Open Food Facts",
      "Carbohydrates 60 g, Open Food Facts", "Sugars 21.5 g, Open Food Facts", "Fibre 0 g, Open Food Facts",
      "Protein 12 g, Open Food Facts", "Sodium 480 mg, Open Food Facts",
    ])
    #expect(lines[0].value == .macro(.kcal, 362))
    #expect(lines[1].value == .macro(.fat, 6.5))
    // Saturated fat is the "of which" field, never the fat.
    guard case .micro(let sat) = lines[2].value else { Issue.record("saturated"); return }
    #expect(sat.key == "saturated_fat" && sat.amount == 1.2 && sat.source == "openfoodfacts")
    #expect(lines[5].value == .macro(.fiber, 0))
    guard case .micro(let na) = lines[7].value else { Issue.record("salt"); return }
    #expect(na.key == "sodium" && na.unit == "mg" && na.amount == 480 && na.source == "openfoodfacts")
    // Only kJ: read as the label reader reads kJ.
    let kj = OpenFoodFacts.labelValues(OFFProduct(nutriments: ["energy": 1515]))
    #expect(kj.map(\.value) == [.macro(.kcal, jsRound(1515 / 4.184))])
  }

  @Test func otherValuesInTheAppsUnitsZerosLeftOut() throws {
    let p = OFFProduct(nutriments: [
      "vitamin-d": 0.00002, "calcium": 0.12, "iron": 0, "folates": 0.0001, "vitamin-b9": 0.00005, "caffeine": 0.04,
      "choline": 0.02, "alcohol": 0,
    ])
    let lines = OpenFoodFacts.otherValues(p)
    #expect(lines.map(\.line) == [
      "Vitamin D 20 µg, Open Food Facts", "Folate (B9) 50 µg, Open Food Facts", "Calcium 120 mg, Open Food Facts",
      "Caffeine 40 mg, Open Food Facts",
    ])
    guard case .micro(let d) = lines[0].value else { Issue.record("vitamin D"); return }
    #expect(d == Micro(key: "vitamin_d", name: "Vitamin D", unit: "µg", amount: 20, source: "openfoodfacts"))
    // A kept line reads back as its value; an edited one loses the source.
    #expect(FoodTables.withoutSource("Vitamin D 25 µg, Open Food Facts") == "Vitamin D 25 µg")
    #expect(FoodTables.sourceLabel("openfoodfacts") == "Open Food Facts")
    #expect(!FoodTables.isFilled("openfoodfacts"))
  }

  static let links = OFFLinks(
    ingredients: [
      "en:wheat-flour": .food(.fineli, "110"), "en:sugar": .food(.fineli, "1"), "en:cane-sugar": .food(.fineli, "1"),
      "en:salt": .food(.fineli, "79"), "en:iodised-salt": .food(.fineli, "30"), "en:mango": .food(.matvaretabellen, "06.542"),
      "en:water": .skip, "en:flavouring": .skip, "en:ferment": .ferment,
    ],
    categories: ["en:flours": .food(.fineli, "110"), "en:wheat-flours": .food(.fineli, "111")])

  @Test func aMixInLabelOrderWithPrintedPercentagesTyped() {
    let p = OFFProduct(
      ingredients: [
        OFFIngredient(id: "en:wheat-flour", text: "vehnäjauho", percent: 60), OFFIngredient(id: "en:water", text: "vesi"),
        OFFIngredient(id: "en:mango", text: "mango"), OFFIngredient(id: "en:e322", text: "lesitiini"),
        OFFIngredient(id: "en:vitamin-d", text: "D-vitamiini"), OFFIngredient(id: "en:whey-powder", text: "herajauhe"),
        OFFIngredient(id: "fi:kaurakuitu", text: "kaurakuitu"),
        OFFIngredient(id: "fi:luonnollisesti-hyvää-joka-päivä-meidän-leipomosta", text: "luonnollisesti hyvää joka päivä meidän leipomosta"),
        OFFIngredient(id: "en:salt", text: "suola", percent: 1.2),
      ])
    let m = OpenFoodFacts.match(p, links: Self.links)
    #expect(m.recipe == [
      RecipeItem(code: "110", grams: 60, typed: true), RecipeItem(table: .matvaretabellen, code: "06.542", grams: 0),
      RecipeItem(code: "79", grams: 1.2, typed: true),
    ])
    #expect(m.unmatched == ["whey powder", "kaurakuitu"])
    #expect(m.suggested == nil)
  }

  @Test func iodisedSaltOnlyWhenTheListSaysSo() {
    func salt(_ text: String, fi: String? = nil, id: String = "en:salt") -> String? {
      OpenFoodFacts.match(OFFProduct(ingredients: [OFFIngredient(id: id, text: text)], ingredientsTextFi: fi), links: Self.links)
        .recipe.first?.code
    }
    #expect(salt("suola") == "79")
    #expect(salt("jodioitu suola") == "30")
    #expect(salt("joderat salt", fi: "vehnäjauho, jodioitu suola") == "30")
    #expect(salt("iodised salt", id: "en:iodised-salt") == "79")
  }

  @Test func theSameFoodTwiceIsOneRow() {
    let both = OFFProduct(ingredients: [
      OFFIngredient(id: "en:sugar", percent: 10), OFFIngredient(id: "en:wheat-flour"), OFFIngredient(id: "en:cane-sugar", percent: 5),
    ])
    #expect(OpenFoodFacts.match(both, links: Self.links).recipe.first == RecipeItem(code: "1", grams: 15, typed: true))
    let one = OFFProduct(ingredients: [OFFIngredient(id: "en:sugar", percent: 10), OFFIngredient(id: "en:cane-sugar")])
    #expect(OpenFoodFacts.match(one, links: Self.links).recipe == [RecipeItem(code: "1", grams: 0)])
  }

  @Test func aSingleFoodIsSuggestedNeverAMixWithIt() {
    // The most specific mapped category.
    let flour = OFFProduct(categories: ["en:plant-based-foods", "en:flours", "en:wheat-flours", "en:unknown"])
    #expect(OpenFoodFacts.match(flour, links: Self.links).suggested == RecipeItem(code: "111", grams: 0))
    // Else the only food ingredient, water and additives aside.
    let only = OFFProduct(ingredients: [OFFIngredient(id: "en:mango"), OFFIngredient(id: "en:water"), OFFIngredient(id: "en:e330")])
    #expect(OpenFoodFacts.match(only, links: Self.links).suggested == RecipeItem(table: .matvaretabellen, code: "06.542", grams: 0))
    // Not with a ferment or an unmatched food beside it.
    let yoghurt = OFFProduct(ingredients: [OFFIngredient(id: "en:mango"), OFFIngredient(id: "en:ferment")])
    #expect(OpenFoodFacts.match(yoghurt, links: Self.links).suggested == nil)
    let two = OFFProduct(ingredients: [OFFIngredient(id: "en:mango"), OFFIngredient(id: "en:corn-fiber")])
    #expect(OpenFoodFacts.match(two, links: Self.links).suggested == nil)
  }

  @Test func barcodesAndTheUserAgent() {
    #expect(OpenFoodFacts.isBarcode("64123456"))
    #expect(OpenFoodFacts.isBarcode("12345678901234"))
    #expect(!OpenFoodFacts.isBarcode("1234567"))
    #expect(!OpenFoodFacts.isBarcode("123456789012345"))
    #expect(!OpenFoodFacts.isBarcode("6412345a"))
    #expect(!OpenFoodFacts.isBarcode("６４１２３４５６"))
    #expect(OpenFoodFacts.url("64123456")?.absoluteString
      == "https://world.openfoodfacts.org/api/v2/product/64123456?fields=product_name,product_name_fi,product_name_en,brands,nutriments,ingredients,ingredients_text_fi,categories_tags,nutrition_data_per")
    #expect(OpenFoodFacts.userAgent(version: "0.1", contact: nil) == "Specimen/0.1 (personal app, one user)")
    #expect(OpenFoodFacts.userAgent(version: "0.1", contact: "$(OFF_CONTACT)") == "Specimen/0.1 (personal app, one user)")
    #expect(OpenFoodFacts.userAgent(version: "0.1", contact: "alias@example.org") == "Specimen/0.1 (alias@example.org)")
  }

  @Test func aFieldWithAValueIsNeverReplaced() {
    let p = OFFProduct(nutriments: ["energy-kcal": 362, "fat": 6.5, "saturated-fat": 1.2, "salt": 1, "vitamin-d": 0.00002, "iron": 0.002])
    let typedIron = Micro(key: "iron", name: "Iron", unit: "mg", amount: 3, source: "entered")
    let tableD = Micro(key: "vitamin_d", name: "Vitamin D", unit: "µg", amount: 1, source: "fineli:1")
    let r = OpenFoodFacts.place(p, empty: [.fat], emptyOfWhich: ["saturated_fat"], current: [typedIron, tableD], review: false)
    // Straight in (2026-11-15): a table's value is replaced, a typed one isn't.
    #expect(r.direct.map(\.line) == [
      "Fat 6.5 g, Open Food Facts", "Saturated fat 1.2 g, Open Food Facts", "Sodium 400 mg, Open Food Facts",
      "Vitamin D 20 µg, Open Food Facts",
    ])
    #expect(r.toReview.isEmpty)
    let sodium = Micro(key: "sodium", name: "Sodium", unit: "mg", amount: 100, source: "entered")
    let reviewed = OpenFoodFacts.place(p, empty: [.kcal], emptyOfWhich: [], current: [sodium], review: true)
    #expect(reviewed.direct.isEmpty)
    #expect(reviewed.toReview.map(\.line) == [
      "Energy 362 kcal, Open Food Facts", "Vitamin D 20 µg, Open Food Facts", "Iron 2 mg, Open Food Facts",
    ])
  }
}
