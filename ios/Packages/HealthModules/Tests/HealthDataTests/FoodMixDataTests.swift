// The mix solver and fill (Food plan step 2c) on real foods from the bundled
// Fineli table: a label made from known weights must give those weights
// back. Wrong weights would fill every value of the mix wrong, with nothing
// on screen to show it.
import Foundation
import HealthCore
import Testing

@testable import HealthData

@Suite struct FoodMixDataTests {
  static var file: FoodTablesFile { FoodTablesDataTests.file }

  static func foods(_ codes: [String]) throws -> [TableFood] {
    try codes.map { try #require(try file.food(.fineli, code: $0)) }
  }

  /// What a pack made of these weights would print, worked out from the
  /// table's own values (no label number typed here).
  static func label(_ foods: [TableFood], _ grams: [Double]) -> [FoodMix.Target: Double] {
    var out: [FoodMix.Target: Double] = [:]
    for t in FoodMix.Target.allCases {
      out[t] = zip(foods, grams).reduce(0) { $0 + (t.value($1.0) ?? 0) * $1.1 / 100 }
    }
    return out
  }

  @Test func aCocoaBiscuitsWeightsComeBack() throws {
    // Wheat flour, sugar, unsalted butter, oat flakes, cocoa, fat-free milk
    // powder, iodised salt: 101.8 g per 100 g (water baked off).
    let foods = try Self.foods(["110", "1", "576", "153", "20", "672", "30"])
    let grams = [40, 25, 18, 10, 5, 3, 0.8]
    let label = Self.label(foods, grams)
    let w = FoodMix.solve(foods, label: label)
    // Flour, oat flakes and cocoa can trade half a gram with almost no
    // change on the label (kcal by 0.015): within 1 g, and the label fits.
    for (a, b) in zip(w, grams) { #expect(abs(a - b) < 1, "\(w)") }
    let fitted = Self.label(foods, w)
    for t in FoodMix.Target.allCases { #expect(abs(fitted[t]! - label[t]!) < 0.01 * t.scale(label[t]!), "\(t)") }
  }

  @Test func aBunWithOnlyTheMainValuesKeepsTheOrder() throws {
    // Flour, fat-free milk powder, rapeseed oil, sugar, yeast, salt; the
    // label has kcal, fat, carbs and protein only: fewer values than
    // ingredients, so the order and the fit decide together.
    let foods = try Self.foods(["110", "672", "535", "1", "26", "30"])
    var label = Self.label(foods, [60, 8, 6, 5, 3, 1.2])
    for t in [FoodMix.Target.saturated, .sugars, .fiber, .salt] { label[t] = nil }
    let w = FoodMix.solve(foods, label: label)
    for i in 1..<w.count { #expect(w[i - 1] >= w[i] - 1e-9, "\(w)") }
    let kcal = zip(foods, w).reduce(0) { $0 + $1.0.macro(.kcal)! * $1.1 / 100 }
    #expect(abs(kcal - label[.kcal]!) < 5, "\(w)")
  }

  @Test func theFillOverRealFoodsWithTheirLinks() throws {
    let foods = try Self.foods(["110", "1", "30"])
    let grams = [70.0, 25, 1]
    let parts = try zip(foods, grams).map { food, g -> MixPart in
      var picks: [FoodTable: TableFood] = [.fineli: food]
      for (t, code) in try Self.file.links(fineli: food.code) { picks[t] = try Self.file.food(t, code: code) }
      return MixPart(grams: g, picks: picks)
    }
    let out = FoodMix.fill([], parts: parts)
    let iron = try #require(out.first { $0.key == "iron" })
    let expected = zip(foods, grams).reduce(0) { $0 + ($1.0.values["Iron mg"] ?? 0) * $1.1 / 100 }
    #expect(abs(iron.amount - expected) < 1e-9)
    #expect(FoodTables.sourceLabel(iron.source)?.hasPrefix("Fineli") == true)
    #expect(out.allSatisfy { FoodMix.parts($0.source) != nil })
  }
}
