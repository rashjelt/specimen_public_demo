// A mixed food (Food plan step 2c): the solver and the fill. A slip here
// proposes wrong weights or fills a wrong value, with nothing on screen to
// show it. The same on real table foods: HealthDataTests/FoodMixDataTests.
import Foundation
import Testing

@testable import HealthCore

@Suite struct FoodMixTests {
  static func food(_ code: String, kcal: Double, fat: Double, sat: Double, carbs: Double, sugars: Double, fiber: Double, protein: Double, sodium: Double) -> TableFood {
    TableFood(
      table: .fineli, code: code, nameEn: "Food \(code)",
      values: [
        "Energy kcal": kcal, "Total Fat g": fat, "Saturated Fat g": sat, "Carbohydrates g": carbs, "Sugars g": sugars,
        "Dietary Fiber g": fiber, "Protein g": protein, "Sodium mg": sodium,
      ])
  }

  static let flour = food("110", kcal: 368, fat: 1.6, sat: 0.3, carbs: 74, sugars: 1, fiber: 3.5, protein: 11.6, sodium: 1)
  static let sugar = food("1", kcal: 400, fat: 0, sat: 0, carbs: 100, sugars: 100, fiber: 0, protein: 0, sodium: 0)
  static let butter = food("500", kcal: 730, fat: 80, sat: 52, carbs: 0.6, sugars: 0.6, fiber: 0, protein: 0.6, sodium: 600)
  static let oats = food("200", kcal: 370, fat: 7, sat: 1.2, carbs: 60, sugars: 1, fiber: 10, protein: 13, sodium: 2)
  static let salt = food("30", kcal: 0, fat: 0, sat: 0, carbs: 0, sugars: 0, fiber: 0, protein: 0, sodium: 38700)

  /// The label a mix of these weights would print, from the foods' values.
  static func label(_ foods: [TableFood], _ grams: [Double]) -> [FoodMix.Target: Double] {
    var out: [FoodMix.Target: Double] = [:]
    for t in FoodMix.Target.allCases {
      out[t] = zip(foods, grams).reduce(0) { $0 + t.value($1.0)! * $1.1 / 100 }
    }
    return out
  }

  static func near(_ a: [Double], _ b: [Double], _ tol: Double = 0.05) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= tol }
  }

  @Test func findsKnownWeights() {
    let foods = [Self.flour, Self.oats, Self.sugar, Self.butter, Self.salt]
    let grams = [45, 25, 15, 12, 1.2]
    let w = FoodMix.solve(foods, label: Self.label(foods, grams))
    #expect(Self.near(w, grams), "\(w)")
  }

  @Test func sumMayPassAHundred() {
    // Water lost in baking: 120 g of ingredients per 100 g of product.
    let foods = [Self.flour, Self.butter, Self.salt]
    let grams = [80, 40, 1.5]
    let w = FoodMix.solve(foods, label: Self.label(foods, grams))
    #expect(Self.near(w, grams), "\(w)")
    #expect(w.reduce(0, +) > 120)
  }

  @Test func neverNegativeAndDescendingInLabelOrder() {
    // The label is best fitted by more flour than sugar, but the list says
    // sugar first: the weights still descend, none below zero.
    let foods = [Self.sugar, Self.flour, Self.salt]
    let w = FoodMix.solve(foods, label: Self.label([Self.flour, Self.sugar], [70, 10]))
    #expect(w.allSatisfy { $0 >= 0 })
    #expect(w[0] >= w[1] - 1e-9 && w[1] >= w[2] - 1e-9, "\(w)")
  }

  @Test func aTypedWeightIsKeptAndTheRestSolvedAgain() {
    let foods = [Self.flour, Self.oats, Self.sugar, Self.butter, Self.salt]
    let grams = [45, 25, 15, 12, 1.2]
    // The right number typed: the rest found as before.
    let right = FoodMix.solve(foods, label: Self.label(foods, grams), fixed: [3: 12])
    #expect(Self.near(right, grams), "\(right)")
    // A wrong one: kept exactly, the rest still in order around it.
    let wrong = FoodMix.solve(foods, label: Self.label(foods, grams), fixed: [2: 20])
    #expect(wrong[2] == 20)
    #expect(wrong[0] >= wrong[1] - 1e-9 && wrong[1] >= 20 - 1e-9 && 20 >= wrong[3] - 1e-9 && wrong[3] >= wrong[4] - 1e-9, "\(wrong)")
  }

  @Test func typedWeightsOutOfOrderStillSolve() {
    let foods = [Self.flour, Self.sugar, Self.butter, Self.salt]
    let w = FoodMix.solve(foods, label: Self.label(foods, [50, 20, 10, 1]), fixed: [0: 5, 2: 30])
    #expect(w[0] == 5 && w[2] == 30)
    #expect(w.allSatisfy { $0 >= 0 && $0.isFinite })
    #expect(w[1] >= 30 - 1e-9 && w[2] >= w[3] - 1e-9, "\(w)")
  }

  @Test func moreIngredientsThanValuesTheOrderDecides() {
    // Two foods the label can't tell apart: an even split, which keeps
    // the order; the sum still fits.
    let twin = TableFood(table: .fineli, code: "111", nameEn: "Twin", values: Self.flour.values)
    let w = FoodMix.solve([Self.flour, twin], label: Self.label([Self.flour], [60]))
    #expect(abs(w[0] + w[1] - 60) < 0.05, "\(w)")
    #expect(w[0] >= w[1] - 1e-6)
    #expect(abs(w[0] - w[1]) < 0.05)
    // Only kcal on the label, three foods: a fit that keeps the order.
    let one = FoodMix.solve([Self.flour, Self.sugar, Self.butter], label: [.kcal: 400])
    #expect(one[0] >= one[1] - 1e-9 && one[1] >= one[2] - 1e-9 && one[2] >= 0)
    let kcal = zip([368.0, 400, 730], one).reduce(0) { $0 + $1.0 * $1.1 / 100 }
    #expect(abs(kcal - 400) < 0.5, "\(one)")
  }

  @Test func nothingToFitLeavesTheFreeWeightsAtZero() {
    #expect(FoodMix.solve([Self.flour, Self.sugar], label: [:]) == [0, 0])
    #expect(FoodMix.solve([Self.flour, Self.sugar], label: [:], fixed: [0: 70]) == [70, 0])
  }

  @Test func aTargetSomeFoodLacksIsLeftOutOfTheFit() {
    var values = Self.sugar.values
    values["Sugars g"] = nil
    let noSugars = TableFood(table: .fineli, code: "1", nameEn: "Sugar", values: values)
    var label = Self.label([Self.flour, Self.sugar], [60, 30])
    label[.sugars] = 0  // a value the fit would chase if it used it
    let w = FoodMix.solve([Self.flour, noSugars], label: label)
    #expect(Self.near(w, [60, 30]), "\(w)")
  }

  @Test func saltFromTheLabelSetsTheSaltsWeight() {
    #expect(FoodMix.Target.salt.value(Self.salt) == 96.75)
    let foods = [Self.flour, Self.salt]
    let w = FoodMix.solve(foods, label: Self.label(foods, [90, 1.5]))
    #expect(abs(w[1] - 1.5) < 0.01, "\(w)")
  }

  // MARK: The fill

  static func part(_ grams: Double, _ values: [String: Double], code: String = "1", usda: [String: Double]? = nil) -> MixPart {
    var picks: [FoodTable: TableFood] = [.fineli: TableFood(table: .fineli, code: code, nameEn: "F\(code)", values: values)]
    if let usda { picks[.usda] = TableFood(table: .usda, code: "9\(code)", nameEn: "U\(code)", values: usda) }
    return MixPart(grams: grams, picks: picks)
  }

  static func value(_ list: [Micro], _ key: String) -> Micro? { list.first { $0.key == key } }

  @Test func scalesEachIngredientAndSums() throws {
    let out = FoodMix.fill(
      [], parts: [Self.part(60, ["Iron mg": 2], code: "1"), Self.part(40, ["Iron mg": 5], code: "2", usda: ["Choline mg": 30])])
    let iron = try #require(Self.value(out, "iron"))
    #expect(abs(iron.amount - (2 * 0.6 + 5 * 0.4)) < 1e-9)
    #expect(iron.source == "mix:fineli")
    #expect(FoodTables.sourceLabel(iron.source) == "Fineli")
  }

  @Test func notAnalysedIsNotZeroTheNinetyPercentRule() throws {
    // Choline only from the 40 g ingredient: 40 % of the weight, left out.
    let out = FoodMix.fill(
      [], parts: [Self.part(60, ["Iron mg": 2], code: "1"), Self.part(40, ["Iron mg": 5], code: "2", usda: ["Choline mg": 30])])
    #expect(Self.value(out, "choline") == nil)
    // 92 g of 100 g have it: given, summed over those that have it.
    let most = FoodMix.fill([], parts: [Self.part(92, ["Iron mg": 2]), Self.part(8, ["Zinc mg": 1], code: "2")])
    #expect(abs(try #require(Self.value(most, "iron")).amount - 1.84) < 1e-9)
    // An analysed zero counts as a value: salt (no iron, 0) completes it.
    let zero = FoodMix.fill([], parts: [Self.part(85, ["Iron mg": 2]), Self.part(15, ["Iron mg": 0], code: "2")])
    #expect(abs(try #require(Self.value(zero, "iron")).amount - 1.7) < 1e-9)
    // A sum of zero isn't listed (as a single food's zero).
    let none = FoodMix.fill([], parts: [Self.part(100, ["Iron mg": 0])])
    #expect(Self.value(none, "iron") == nil)
  }

  @Test func theSourceNamesItsTables() throws {
    let out = FoodMix.fill(
      [], parts: [Self.part(50, ["Iron mg": 2]), Self.part(50, [:], code: "2", usda: ["Iron mg": 3])])
    let iron = try #require(Self.value(out, "iron"))
    #expect(iron.source == "mix:fineli,usda")
    #expect(FoodTables.sourceLabel(iron.source) == "Fineli and USDA")
    #expect(FoodMix.label(["fineli", "matvaretabellen", "usda"]) == "Fineli, Matvaretabellen and USDA")
    #expect(FoodTables.isFilled(iron.source))
    // Within the 80 characters a source may have.
    #expect((FoodMix.prefix + FoodMix.partOrder.joined(separator: ",")).count <= 80)
  }

  @Test func ownValuesKeptAndOldFillsReplaced() throws {
    let current = [
      Micro(key: "iron", name: "Iron", unit: "mg", amount: 9, source: FoodTables.entered),
      Micro(key: "zinc", name: "Zinc", unit: "mg", amount: 7, source: "fineli:5"),
    ]
    let out = FoodMix.fill(current, parts: [Self.part(100, ["Iron mg": 2, "Calcium mg": 10])])
    #expect(Self.value(out, "iron")?.amount == 9)
    #expect(Self.value(out, "iron")?.source == FoodTables.entered)
    #expect(Self.value(out, "zinc") == nil)
    #expect(Self.value(out, "calcium")?.source == "mix:fineli")
  }

  @Test func anEstimateIsScaledInUnderTheSameRule() throws {
    let a = TableFood(table: .fineli, code: "858", nameEn: "Egg", values: ["Iron mg": 1.8])
    let profile = FoodProfile(
      id: "egg", nameFi: "Kananmuna", nameEn: "Egg", search: "egg", food: a,
      estimates: [ProfileEstimate(nutrient: "Biotin", amount: 20, unit: "µg")])
    let mostly = FoodMix.fill(
      [], parts: [MixPart(grams: 95, picks: [.fineli: a], profile: profile), Self.part(5, ["Iron mg": 1], code: "2")])
    let biotin = try #require(Self.value(mostly, "biotin"))
    #expect(abs(biotin.amount - 19) < 1e-9)
    #expect(biotin.source == "mix:estimate")
    #expect(FoodTables.isEstimate(biotin.source))
    #expect(FoodTables.sourceLabel(biotin.source) == "estimate")
    let little = FoodMix.fill(
      [], parts: [Self.part(60, ["Iron mg": 1], code: "2"), MixPart(grams: 40, picks: [.fineli: a], profile: profile)])
    #expect(Self.value(little, "biotin") == nil)
  }

  @Test func macrosForTheEmptyFieldsAndTheFitLine() throws {
    let parts = [MixPart(grams: 80, picks: [.fineli: Self.flour]), MixPart(grams: 40, picks: [.fineli: Self.butter])]
    let m = FoodMix.macros(parts)
    let kcal: Double = 368 * 0.8 + 730 * 0.4
    let fat: Double = 1.6 * 0.8 + 80 * 0.4
    #expect(abs(try #require(m[.kcal]) - kcal) < 1e-9)
    #expect(abs(try #require(m[.fat]) - fat) < 1e-9)
    #expect(FoodMix.warning(m, form: [.fat: m[.fat]!]) == nil)
    #expect(FoodMix.warning(m, form: [.fat: 20])?.hasPrefix("Differs from the label: fat 33.3 g, label 20 g") == true)
  }

  @Test func aMixedLineReadBackWithoutItsSource() {
    #expect(FoodTables.withoutSource("Iron 4.1 mg, Fineli and USDA") == "Iron 4.1 mg")
    #expect(FoodTables.withoutSource("Iron 4.1 mg, Fineli, Matvaretabellen and USDA") == "Iron 4.1 mg")
    #expect(FoodTables.withoutSource("Biotin 19 µg, estimate") == "Biotin 19 µg")
    #expect(FoodTables.withoutSource("Iron 4.1 mg, Fineli") == "Iron 4.1 mg")
  }

  @Test func theRecipeKeepsItsNumbersAsEntered() throws {
    let items = [RecipeItem(code: "110", grams: 45.25, typed: true), RecipeItem(code: "30", grams: 1.2)]
    let json = try JSONEncoder().encode(items)
    #expect(try JSONDecoder().decode([RecipeItem].self, from: json) == items)
    #expect(FoodMix.shown(43.2149) == 43.2)
  }

  /// Step 3: an item names its table; a Fineli item is written and read as
  /// before step 3 (no "table" key), so saved recipes stay valid.
  @Test func aRecipeItemNamesItsTableOnlyWhenNotFineli() throws {
    let enc = JSONEncoder()
    enc.outputFormatting = .sortedKeys
    let fineli = String(decoding: try enc.encode(RecipeItem(code: "110", grams: 45.25)), as: UTF8.self)
    #expect(fineli == #"{"fineli":"110","grams":45.25,"typed":false}"#)
    let other = RecipeItem(table: .matvaretabellen, code: "06.517", grams: 3, typed: true)
    let text = String(decoding: try enc.encode(other), as: UTF8.self)
    #expect(text == #"{"fineli":"06.517","grams":3,"table":"matvaretabellen","typed":true}"#)
    #expect(try JSONDecoder().decode(RecipeItem.self, from: Data(text.utf8)) == other)
    let old = try JSONDecoder().decode(RecipeItem.self, from: Data(#"{"fineli":"30","grams":1.2,"typed":false}"#.utf8))
    #expect(old == RecipeItem(code: "30", grams: 1.2))
    // An unknown table is refused, never read as Fineli.
    #expect(throws: (any Error).self) {
      try JSONDecoder().decode(RecipeItem.self, from: Data(#"{"fineli":"1","grams":1,"typed":false,"table":"x"}"#.utf8))
    }
  }

  /// A Matvaretabellen or USDA row gives the mix its macros like a Fineli one.
  @Test func aMixRowFromAnotherTableCountsForTheMacros() throws {
    let mango = TableFood(table: .matvaretabellen, code: "06.542", nameEn: "Mango", values: ["Energy kcal": 60, "Total Fat g": 0.4])
    let m = FoodMix.macros([MixPart(grams: 100, picks: [.matvaretabellen: mango])])
    #expect(m[.kcal] == 60)
    #expect(m[.fat] == 0.4)
  }
}
