// A caffeine drink's tile (UI critique plan step 4; the mg first since the
// substances tab plan step A). Expected values are the hand calculations in
// decisions.md "UI critique step 4" and in docs/substances-tab-plan.md.
import Foundation
import Testing

@testable import HealthCore

@Suite struct DrinkTileTests {
  /// 42 kcal and 32 mg caffeine per 100 ml.
  let label = [Micro(key: "caffeine", name: "Caffeine", unit: "mg", amount: 32)]

  @Test func aServingShowsItsMgMlAndKcal() {
    let v = DrinkTile.values(kcal100: 42, micros: label, serving: 330, defaultGrams: 250)
    #expect(v.ml == 330)
    #expect(abs(v.kcal - 138.6) < 1e-9)
    #expect(abs(v.caffeineMg! - 105.6) < 1e-9)
    #expect(DrinkTile.text(v) == "106 mg, 330 ml, 139 kcal")
  }

  /// The plan's example: 500 ml × 47 / 100 = 235 kcal, 500 × 32 / 100 = 160 mg.
  @Test func theMgLeads() {
    #expect(DrinkTile.text(kcal100: 47, micros: label, serving: 500, defaultGrams: nil) == "160 mg, 500 ml, 235 kcal")
  }

  @Test func noServingFallsBackToTheDefaultGramsAsATapDoes() {
    #expect(DrinkTile.text(kcal100: 42, micros: label, serving: nil, defaultGrams: 250) == "80 mg, 250 ml, 105 kcal")
  }

  @Test func neitherFallsBackTo100Ml() {
    #expect(DrinkTile.text(kcal100: 42, micros: label, serving: nil, defaultGrams: nil) == "32 mg, 100 ml, 42 kcal")
  }

  @Test func noCaffeineOnTheLabelLeavesTheMgOut() {
    let v = DrinkTile.values(kcal100: 42, micros: [], serving: 330, defaultGrams: nil)
    #expect(v.caffeineMg == nil)
    #expect(DrinkTile.text(v) == "330 ml, 139 kcal")
  }
}
