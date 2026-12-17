// Substances' sections (SubstancesView.swift lays them out): Alcohol,
// Caffeine and Nicotine with their big buttons. Night out is a sheet
// (NightOutSheet.swift) since 2026-12-15.
import HealthCore
import HealthData
import SwiftUI

extension SubstancesView {
  // MARK: Sections

  func alcoholSection(_ home: SubstancesHome, _ alcohol: AlcoholSummary, on: Bool, from: Double) -> some View {
    let line =
      on
      ? "\(Format.drinksText(alcohol.drinks)), \(Format.num(alcohol.grams, 0)) g"
      : alcohol.grams > 0 ? "Today \(Format.drinksText(alcohol.drinks)), \(Format.num(alcohol.grams, 0)) g" : "None today"
    let drinks = home.foods.filter { $0.substance == "alcohol" }
    return ButtonSection(title: "Alcohol", line: line) {
      ForEach(drinks) { f in
        bigButton(
          food: f, sub: "\(Format.metric(f.serving ?? f.defaultGrams)) ml\(f.abv.map { $0 > 0 ? ", \(Format.kg($0)) %" : "" } ?? "")",
          home, from: from)
      }
      Button {
        sheet = .drink
      } label: {
        // As tall as its row, as `BigButton` (a two-line drink beside it).
        Text("+ Drink").frame(minHeight: 40, maxHeight: .infinity)
      }
      .buttonStyle(.dashed)
    }
  }

  func caffeineSection(_ home: SubstancesHome, _ foods: [FoodLog], _ intake: [IntakeLog], on: Bool, from: Double)
    -> some View
  {
    let mg = Exposures.caffeineIn(foods, intake, from: from, to: .infinity).mg
    let clear = CaffeineClearance.clearAt(
      foods, intake, now: epochMs(now), halfLifeH: home.settings.halfLifeH,
      belowMg: home.settings.caffeineFreeLevel.freeMg)
    let products = home.products.filter { $0.substance == "caffeine" }
    let caffeineFoods = home.foods.filter { $0.substance == "caffeine" }
    return ButtonSection(
      title: "Caffeine", line: Format.caffeineLine(mg: mg, clearAt: clear.map(dateFromMs), now: now, tonight: on, noneWithClear: false),
      isEmpty: products.isEmpty && caffeineFoods.isEmpty && !editing
    ) {
      ForEach(products) { p in
        bigButton(product: p, sub: p.unit == Intake.mgUnit ? "type the mg" : p.strengthText, home, from: from)
      }
      ForEach(caffeineFoods) { f in
        bigButton(
          food: f,
          sub: DrinkTile.text(kcal100: f.per100.kcal, micros: f.micros, serving: f.serving, defaultGrams: f.defaultGrams),
          home, from: from)
      }
      if editing {
        addTile("+ Calorie-free", .product(substance: "caffeine", nil))
        addTile("+ With calories", .food(substance: "caffeine", nil))
      }
    }
  }

  func nicotineSection(_ home: SubstancesHome, _ intake: [IntakeLog], on: Bool, from: Double) -> some View {
    let n = Exposures.nicotineIn(intake, from: from, to: .infinity)
    let line =
      n.units > 0
      ? "\(Format.unitCounts(n.byUnit))\(n.mg.map { ", \(Format.num($0, 0)) mg" } ?? ""), last \(Format.clock(Timestamp.parse(n.lastAt!)!))"
      : on ? "None tonight" : "None today"
    let products = home.products.filter { $0.substance == "nicotine" }
    return ButtonSection(title: "Nicotine", line: line, isEmpty: products.isEmpty && !editing) {
      ForEach(products) { p in bigButton(product: p, sub: p.strengthText, home, from: from) }
      if editing { addTile("+ Nicotine", .product(substance: "nicotine", nil)) }
    }
  }

  /// A drink or caffeine with calories: a tap logs it; in Edit mode a tap
  /// edits it and × deletes it (to Library's Deleted); hold it for both.
  private func bigButton(food f: FoodItem, sub: String, _ home: SubstancesHome, from: Double) -> some View {
    BigButton(
      name: f.name, sub: sub, count: Double(home.count(food: f.id, from: from)), editing: editing,
      edit: { sheet = .item(.food(substance: f.substance ?? "", f)) },
      remove: .delete(f.name) { deleting = Deleting(kind: "food", id: f.id, name: f.name) }
    ) { tap(food: f, home) }
  }

  /// A calorie-free caffeine or a nicotine product, as `bigButton(food:)`.
  private func bigButton(product p: IntakeProduct, sub: String, _ home: SubstancesHome, from: Double) -> some View {
    BigButton(
      name: p.name, sub: sub, count: home.count(product: p.id, from: from), editing: editing,
      edit: { sheet = .item(.product(substance: p.substance, p)) },
      remove: .delete(p.name) { deleting = Deleting(kind: "product", id: p.id, name: p.name) }
    ) { tap(product: p, home) }
  }

  /// Edit mode's "+ Add" in a grid, the "+ Drink" look.
  private func addTile(_ title: String, _ edit: SubstanceEdit) -> some View {
    Button {
      sheet = .item(edit)
    } label: {
      Text(title).frame(minHeight: 40, maxHeight: .infinity)
    }
    .buttonStyle(.dashed)
  }
}
