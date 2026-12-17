// The food table rules of docs/nutrition-data.md (Food plan step 2a): what
// each column becomes, the fill's priority, the warning, the Check: line and
// the search. A slip here fills a wrong value without anything on screen to
// show it, hence the tests.
import Foundation
import Testing

@testable import HealthCore

@Suite struct FoodTablesTests {
  static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

  static func header(_ file: String) throws -> [String] {
    let text = try String(contentsOf: repo.appendingPathComponent("data/food-tables/\(file)"), encoding: .utf8)
    return text.prefix { $0 != "\n" && $0 != "\r\n" }.split(separator: ";").map(String.init)
  }

  static let idColumns: Set<String> = ["FOODID", "FDCID", "NDB", "Name FI", "Name EN", "Food Group", "Category"]

  static func food(_ t: FoodTable, _ code: String, _ values: [String: Double]) -> TableFood {
    TableFood(table: t, code: code, nameEn: "Food \(code)", values: values)
  }

  // MARK: Columns

  /// Every column of the three CSVs, as the ingredient's list shows it: the
  /// app's own name for a nutrient it knows, the document's for the rest.
  @Test func everyColumnBecomesTheDocumentsNutrient() throws {
    var shown: [String: String] = [:]
    var skipped: [String: FoodTables.ColumnRule] = [:]
    for file in ["fineli_per100g.csv", "matvaretabellen_per100g.csv", "usda_per100g.csv"] {
      var keys: Set<String> = []
      for column in try Self.header(file) where !Self.idColumns.contains(column) {
        let food = Self.food(.fineli, "1", [column: 2])
        if case .nutrient = FoodTables.rule(column) {
          let made = try #require(FoodTables.analysed(food).first?.micro, "\(column)")
          #expect(keys.insert(made.key).inserted, "two columns of \(file) on \(made.key)")
          shown[column] = "\(made.name) \(made.unit)"
        } else {
          skipped[column] = FoodTables.rule(column)
        }
      }
    }
    #expect(
      shown == [
        "Tryptophan g": "Tryptophan g", "Histidine g": "Histidine g", "Isoleucine g": "Isoleucine g",
        "Leucine g": "Leucine g", "Lysine g": "Lysine g", "Methionine g": "Methionine g", "Cystine g": "Cystine g",
        "Phenylalanine g": "Phenylalanine g", "Tyrosine g": "Tyrosine g", "Threonine g": "Threonine g",
        "Valine g": "Valine g", "Arginine g": "Arginine g", "Alanine g": "Alanine g",
        "Aspartic Acid g": "Aspartic acid g", "Glutamic Acid g": "Glutamic acid g", "Glycine g": "Glycine g",
        "Proline g": "Proline g", "Serine g": "Serine g", "Starch g": "Starch g", "Omega-6 g": "Omega-6 g",
        "Omega-3 g": "Omega-3 g", "EPA mg": "EPA mg", "DHA mg": "DHA mg", "Trans Fat g": "Trans fat g",
        "CLA g": "CLA g", "Cholesterol mg": "Cholesterol mg", "Phytosterols mg": "Phytosterols mg",
        "Organic Acids g": "Organic acids g", "Ash g": "Ash g", "Potassium mg": "Potassium mg",
        "Phosphorus mg": "Phosphorus mg", "Calcium mg": "Calcium mg", "Sodium mg": "Sodium mg",
        "Magnesium mg": "Magnesium mg", "Iron mg": "Iron mg", "Zinc mg": "Zinc mg", "Copper mg": "Copper mg",
        "Manganese mg": "Manganese mg", "Iodine µg": "Iodine µg", "Molybdenum µg": "Molybdenum µg",
        "Selenium µg": "Selenium µg", "Fluoride µg": "Fluoride mg", "Chromium µg": "Chromium µg",
        "Vitamin A µg": "Vitamin A µg", "Vitamin D µg": "Vitamin D µg", "Vitamin E mg": "Vitamin E mg",
        "Vitamin K1 µg": "Vitamin K µg", "Vitamin K2 µg": "Vitamin K2 µg", "Vitamin C mg": "Vitamin C mg",
        "Vitamin B1 mg": "Thiamin (B1) mg", "Vitamin B2 mg": "Riboflavin (B2) mg", "Vitamin B3 mg": "Niacin (B3) mg",
        "Vitamin B5 mg": "Pantothenic acid (B5) mg", "Vitamin B6 mg": "Vitamin B6 mg",
        "Vitamin B9 µg": "Folate (B9) µg", "Vitamin B12 µg": "Vitamin B12 µg", "Choline mg": "Choline mg",
        "Betaine mg": "Betaine mg", "Beta-Carotene µg": "Beta-carotene µg", "Alpha-Carotene µg": "Alpha-carotene µg",
        "Beta-Cryptoxanthin µg": "Beta-cryptoxanthin µg", "Lycopene µg": "Lycopene µg",
        "Lutein + Zeaxanthin µg": "Lutein + zeaxanthin µg", "Caffeine mg": "Caffeine mg",
        "Theobromine mg": "Theobromine mg", "Quercetin mg": "Quercetin mg", "Myricetin mg": "Myricetin mg",
      ])
    #expect(
      skipped == [
        "Energy kJ": .macro, "Energy kcal": .macro, "Protein g": .macro, "Carbohydrates g": .macro,
        "Dietary Fiber g": .macro, "Total Fat g": .macro, "Sugars g": .ofWhich, "Saturated Fat g": .ofWhich,
        "Monounsaturated Fat g": .ofWhich, "Polyunsaturated Fat g": .ofWhich, "Sugar Alcohols g": .never,
        "Alcohol g": .never, "DPA mg": .never,
      ])
  }

  @Test func neverIncludedLinesStayOut() {
    for column in [
      "Water g", "Niacin equivalents mg", "Salt g", "Retinol µg", "Total carotenoids µg", "Lactose g", "Linoleic acid g",
      "Soluble fibre g", "Whey g", "Total fatty acids g",
    ] {
      #expect(FoodTables.rule(column) == .never, "\(column)")
    }
    #expect(FoodTables.rule("Vitamin B3 mg") == .nutrient(name: "Vitamin B3", unit: "mg"))
  }

  @Test func zerosAreLeftOutButCounted() {
    let f = Self.food(.fineli, "1", ["Iron mg": 0, "Zinc mg": 1.5, "Vitamin C mg": 0])
    let filled = FoodTables.fill([], picks: [.fineli: f])
    #expect(filled.map(\.key) == ["zinc"])
    // Fineli's analysed zero isn't filled by a later table.
    let m = Self.food(.matvaretabellen, "05.034", ["Iron mg": 3])
    #expect(FoodTables.fill([], picks: [.fineli: f, .matvaretabellen: m]).map(\.key) == ["zinc"])
  }

  // MARK: The fill

  @Test func fineliFirstThenMatvaretabellenThenUsda() {
    let f = Self.food(.fineli, "11005", ["Iron mg": 4.1, "Iodine µg": 20])
    let m = Self.food(.matvaretabellen, "05.034", ["Iron mg": 3, "Iodine µg": 0.7, "Copper mg": 0.4])
    let u = Self.food(.usda, "173904", ["Iron mg": 5, "Copper mg": 0.5, "Lysine g": 0.6, "Vitamin B5 mg": 1.1])
    let filled = FoodTables.fill([], picks: [.fineli: f, .matvaretabellen: m, .usda: u])
    let byKey = Dictionary(uniqueKeysWithValues: filled.map { ($0.key, $0) })
    #expect(byKey["iron"]?.amount == 4.1)
    #expect(byKey["iron"]?.source == "fineli:11005")
    #expect(byKey["iodine"]?.amount == 20)
    #expect(byKey["copper"]?.source == "matvaretabellen:05.034")
    #expect(byKey["pantothenic_acid"]?.source == "usda:173904")
    #expect(byKey["x_lysine_g"]?.amount == 0.6)
  }

  @Test func neverSeleniumIodineVitaminDFromUsdaWhenFineliHasOne() {
    let f = Self.food(.fineli, "1", ["Selenium µg": 0, "Vitamin D µg": 0])
    let u = Self.food(.usda, "2", ["Selenium µg": 30, "Vitamin D µg": 2, "Iron mg": 1])
    #expect(FoodTables.fill([], picks: [.fineli: f, .usda: u]).map(\.key) == ["iron"])
    // Without a Fineli value USDA may fill them.
    #expect(FoodTables.fill([], picks: [.usda: u]).map(\.key).sorted() == ["iron", "selenium", "vitamin_d"])
  }

  @Test func theFormsValuesAreNeverReplaced() {
    let typed = Micro(key: "iron", name: "Iron", unit: "mg", amount: 9, source: "entered")
    let old = Micro(key: "zinc", name: "Zinc", unit: "mg", amount: 2)
    let earlier = Micro(key: "copper", name: "Copper", unit: "mg", amount: 0.2, source: "fineli:1")
    let f = Self.food(.fineli, "2", ["Iron mg": 4, "Zinc mg": 1, "Calcium mg": 30])
    let filled = FoodTables.fill([typed, old, earlier], picks: [.fineli: f])
    #expect(filled.contains(typed))
    #expect(filled.contains(old))
    // Another Fineli pick replaces the earlier one's values.
    #expect(!filled.contains(earlier))
    #expect(filled.first { $0.key == "calcium" }?.source == "fineli:2")
    #expect(filled.count == 3)
  }

  @Test func picksFromSavedSources() {
    let list = [
      Micro(key: "iron", name: "Iron", unit: "mg", amount: 4, source: "fineli:11005"),
      Micro(key: "zinc", name: "Zinc", unit: "mg", amount: 1, source: "matvaretabellen:05.034"),
      Micro(key: "copper", name: "Copper", unit: "mg", amount: 1, source: "entered"),
      Micro(key: "calcium", name: "Calcium", unit: "mg", amount: 1),
    ]
    #expect(FoodTables.picked(list) == [.fineli: "11005", .matvaretabellen: "05.034"])
    #expect(FoodTables.sourceLabel("usda:1") == "USDA")
    #expect(FoodTables.sourceLabel("entered") == "entered")
    #expect(FoodTables.sourceLabel(nil) == nil)
  }

  // MARK: Saved with each value

  @Test func sourceIsSavedOnlyWhenThere() throws {
    let plain = try String(decoding: JSONEncoder().encode(Micro(key: "iron", name: "Iron", unit: "mg", amount: 4)), as: UTF8.self)
    #expect(!plain.contains("source"))
    let m = Micro(key: "x_choline_mg", name: "Choline", unit: "mg", amount: 30, source: "usda:1")
    let back = try JSONDecoder().decode(Micro.self, from: JSONEncoder().encode(m))
    #expect(back == m)
    #expect(Micros.canonical([m, Micro(key: "salt", name: "Salt", unit: "g", amount: 1, source: "entered")]).map(\.source) == [
      "entered", "usda:1",
    ])
  }

  // MARK: The warning

  @Test func warnsAbove10PercentAnd2Grams() {
    let f = Self.food(.fineli, "1", ["Energy kcal": 380, "Total Fat g": 12, "Carbohydrates g": 60, "Protein g": 2.5])
    #expect(
      FoodTables.macroWarning(f, form: [.kcal: 350, .fat: 3, .carbs: 66, .protein: 2])
        == "Differs from the label: fat 12 g, label 3 g")
    // 30 kcal is over 20 but under 10 % of 350; 50 is over 10 % of 330.
    #expect(FoodTables.macroWarning(f, form: [.kcal: 350]) == nil)
    #expect(FoodTables.macroWarning(f, form: [.kcal: 330, .fat: 10.5]) == "Differs from the label: energy 380 kcal, label 330 kcal")
    #expect(FoodTables.macroWarning(f, form: [:]) == nil)
  }

  // MARK: The Check: line

  @Test func checkLineFollowsTheDocument() {
    let needs: [String: Double] = ["iodine": 150, "iron": 9, "selenium": 90, "vitamin_c": 110]
    let f = Self.food(.fineli, "11005", ["Iodine µg": 20, "Iron mg": 4, "Selenium µg": 12, "Vitamin C mg": 1])
    let m = Self.food(.matvaretabellen, "05.034", ["Iodine µg": 0.7, "Iron mg": 3.5, "Vitamin C mg": 0])
    let u = Self.food(.usda, "1", ["Iron mg": 1.2, "Selenium µg": 40, "Choline mg": 300])
    // The document's first case.
    #expect(FoodTables.checkLine([.fineli: f, .matvaretabellen: m], needs: needs) == "Check: Iodine Fineli 20 µg, Matvaretabellen 0.7 µg")
    // Fineli against Matvaretabellen first; selenium Fineli–USDA is expected; vitamin C under 5 %; choline has no need.
    #expect(
      FoodTables.checkLine([.fineli: f, .matvaretabellen: m, .usda: u], needs: needs)
        == "Check: Iodine Fineli 20 µg, Matvaretabellen 0.7 µg; Iron Fineli 4 mg, Matvaretabellen 3.5 mg, USDA 1.2 mg")
    #expect(FoodTables.checkLine([.fineli: f], needs: needs) == nil)
  }

  @Test func dailyNeedsFromNnr() throws {
    let values = try #require(Nnr.values(sex: .male, age: 40))
    let needs = FoodTables.dailyNeeds(values, dailyKcal: 2500)
    #expect(needs["iodine"] == 150)
    #expect(needs["sodium"] == nil)
    #expect(abs(needs["thiamin"]! - 0.1 * 2500 * 4.184 / 1000) < 1e-9)
    #expect(FoodTables.dailyNeeds(values, dailyKcal: nil)["thiamin"] == nil)
  }

  // MARK: Search

  @Test func foldMatchesTheScript() {
    // scripts/food-tables.test.ts folds the same names the same way.
    #expect(FoodTables.fold("PÄÄRYNÄ, KUORINEEN") == "paaryna kuorineen")
    #expect(FoodTables.fold("Crème fraîche 35%") == "creme fraiche 35")
    #expect(FoodTables.words("a oat") == ["oat"])
  }

  @Test func enrichedGrainsAreHidden() {
    func usda(_ name: String) -> TableFood { TableFood(table: .usda, code: "1", nameEn: name, values: [:]) }
    #expect(FoodTables.hidden(usda("Wheat flour, white, all-purpose, enriched, bleached")))
    #expect(FoodTables.hidden(usda("Snacks, pretzels, hard, plain, made with enriched flour, unsalted")))
    #expect(!FoodTables.hidden(usda("Wheat flour, white, all-purpose, unenriched")))
    #expect(!FoodTables.hidden(TableFood(table: .fineli, code: "1", nameEn: "ENRICHED", values: [:])))
  }

  @Test func rankedByTextThenMacros() {
    func fineli(_ code: String, _ fi: String, _ en: String, kcal: Double) -> TableFood {
      TableFood(table: .fineli, code: code, nameFi: fi, nameEn: en, values: ["Energy kcal": kcal])
    }
    let foods = [
      fineli("1", "KAURALEIPÄ", "OAT BREAD", kcal: 250),
      fineli("2", "KAURAHIUTALE", "OAT FLAKES", kcal: 370),
      fineli("3", "KAURAHIUTALE, TÄYSJYVÄ", "OAT FLAKES, WHOLEGRAIN", kcal: 360),
      fineli("4", "PUURO, KAURA", "PORRIDGE, OAT", kcal: 60),
    ]
    #expect(FoodTables.rank(foods, query: "kaurahiutale", form: [.kcal: 362]).map(\.code) == ["2", "3"])
    // Both words found beats one; then the name's start; then closer kcal.
    #expect(FoodTables.rank(foods, query: "oat flakes", form: [.kcal: 362]).map(\.code) == ["2", "3", "1", "4"])
    // The food whose kcal fits the form leads a weaker name match; then
    // equal text matches by the closer kcal.
    #expect(FoodTables.rank(foods, query: "kaura", form: [.kcal: 60]).map(\.code) == ["4", "1", "3", "2"])
    // An empty form fits nothing: by the name as before.
    #expect(FoodTables.rank(foods, query: "kaura", form: [:]).map(\.code) == ["1", "2", "3", "4"])
    #expect(FoodTables.rank(foods, query: "", form: [:]).isEmpty)
    // English only (2026-11-16): the English name shows, the Finnish one still finds it.
    #expect(foods[2].title == "Oat flakes, wholegrain")
    #expect(foods[2].names == FoodName("Oat flakes, wholegrain"))
    #expect(foods[1].macroLine == "370 kcal, F –, C –, P –")
  }

  /// 2026-11-15: three tables ranked together. A bug here would only show
  /// as a worse first result, never as an error.
  @Test func rankedTogetherAcrossTables() {
    func food(_ t: FoodTable, _ code: String, _ en: String, _ v: [String: Double]) -> TableFood {
      TableFood(table: t, code: code, nameEn: en, values: v)
    }
    let oat = ["Energy kcal": 370.0, "Total Fat g": 7, "Carbohydrates g": 58, "Protein g": 13]
    let foods = [
      food(.usda, "u", "Oats", oat),
      food(.matvaretabellen, "m", "Oats", oat),
      food(.fineli, "f", "Oats", oat),
      food(.fineli, "b", "Oats, bran", ["Energy kcal": 250.0, "Protein g": 17]),
      food(.usda, "w", "Oats, whole grain", oat),
      food(.fineli, "n", "Oats", ["Energy kcal": 100.0]),
    ]
    // A tie: Fineli, Matvaretabellen, USDA.
    #expect(FoodTables.rank(foods, query: "oats", form: [:]).prefix(4).map(\.code) == ["f", "n", "m", "u"])
    // A fitting food before a closer name: "n" is named "Oats" exactly, its kcal is off.
    let form: [MacroKey: Double] = [.kcal: 365, .protein: 13]
    #expect(FoodTables.rank(foods, query: "oats", form: form).map(\.code) == ["f", "m", "u", "w", "n", "b"])
    // More words found still comes first, fit or not.
    #expect(FoodTables.rank(foods, query: "oats bran", form: form).first?.code == "b")
    #expect(FoodTables.fits(foods[0], form: form))
    #expect(!FoodTables.fits(foods[3], form: form))
    // Nothing in common with the form: no fit.
    #expect(!FoodTables.fits(food(.fineli, "x", "Oats", ["Total Fat g": 7]), form: form))
    #expect(!FoodTables.fits(foods[0], form: [:]))
  }
}
