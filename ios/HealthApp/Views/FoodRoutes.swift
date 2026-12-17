// What the composer (FoodComposer.swift) works on and where a Food sheet
// goes: an ingredient in the composer, what it opens with, the pushed
// screens and a logged meal's own sheet.
import HealthCore
import HealthData
import SwiftUI

/// One ingredient in the composer; `grams` as typed.
struct ComposerItem: Identifiable, Hashable {
  let id: String
  let foodId: String
  /// The name and the brand.
  var names: FoodName
  var per100: Per100
  /// The grams as shown. Once they show anything else than they opened
  /// with, the saved grams go, so grams typed back are saved as typed.
  var grams: String {
    didSet { if !savedGrams.unchanged(grams) { savedGrams = ReadBack(nil) } }
  }
  /// The grams it opened with: shown rounded, kept in full while left alone.
  private var savedGrams: ReadBack
  var unit: String
  var micros: [Micro]
  var substance: String?

  init(childId: String = UUID().uuidString.lowercased(), food: FoodItem, grams: Double? = nil) {
    id = childId
    foodId = food.id
    names = food.names
    per100 = food.per100
    savedGrams = ReadBack(grams ?? food.defaultGrams ?? 100)
    self.grams = savedGrams.text
    unit = food.unit
    micros = food.micros
    substance = food.substance
  }

  /// An item of the logged `entry`, with the label Save keeps (`LoggedEntry.editLabel`).
  init(logged i: LoggedItem, in entry: LoggedEntry, food: FoodItem?) {
    let l = entry.editLabel(foodId: i.foodId, food: food) ?? EditLabel(i)
    id = i.id
    foodId = i.foodId ?? ""
    savedGrams = ReadBack(i.grams)
    grams = savedGrams.text
    (names, per100, unit, micros, substance) = (l.names, l.per100, l.unit, l.micros, l.substance)
  }

  mutating func take(_ l: EditLabel) { (names, per100, unit, micros, substance) = (l.names, l.per100, l.unit, l.micros, l.substance) }

  var parsedGrams: Double { savedGrams.value(grams) ?? .nan }
  var microsCovered: Bool { Micros.covered(micros, substance: substance) }
  static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.grams == b.grams && a.names == b.names }
  func hash(into h: inout Hasher) { h.combine(id) }
}

/// What the composer opens with and what its buttons do.
struct ComposeSpec: Hashable {
  enum Mode: Hashable {
    /// Log to a day, from a saved meal (its id) or not.
    case log(day: String, mealId: String?)
    /// A logged meal: Save, Delete, its time.
    case entry(id: String)
    /// Library: a saved meal (nil = new).
    case savedMeal(id: String?)
    /// Suggest a meal → Edit before logging: logs today and keeps the suggestion.
    case suggestion(SuggestPick)
  }
  let title: String
  let name: String
  let items: [ComposerItem]
  let mode: Mode
}

enum FoodRoute: Hashable {
  case compose(ComposeSpec)
  /// Edit an ingredient (nil = new), with a name to start from; a new one
  /// from a meal's scan carries the barcode to look up (Food plan step 3).
  case ingredient(id: String?, name: String, barcode: String? = nil)
}

extension FoodHome {
  /// Ingredients most used first, then by name.
  var foodsByUse: [FoodItem] {
    let use = useCounts.foods
    return foods.sorted { (use[$0.id] ?? 0, $1.name) > (use[$1.id] ?? 0, $0.name) }
  }

  var mealsByUse: [SavedMeal] {
    let use = useCounts.meals
    return meals.filter { !$0.archived }.sorted { (use[$0.id] ?? 0, $1.name) > (use[$1.id] ?? 0, $0.name) }
  }

  func macros(of meal: SavedMeal) -> Macros {
    Nutrition.entryMacros(meal.items.compactMap { i in food(i.foodId).map { .init(grams: i.grams, per100: $0.per100) } })
  }

  func items(of meal: SavedMeal) -> [ComposerItem] {
    meal.items.compactMap { i in food(i.foodId).map { ComposerItem(food: $0, grams: i.grams) } }
  }
}

/// A pushed screen in a Food sheet.
struct FoodRouteView: View {
  let session: UserSession
  let home: FoodHome
  let route: FoodRoute
  @Binding var path: [FoodRoute]
  let done: () -> Void

  var body: some View {
    switch route {
    case .compose(let spec):
      ComposerView(session: session, home: home, spec: spec, path: $path, done: done)
    case .ingredient(let id, let name, let barcode):
      IngredientFormView(
        session: session, food: home.food(id), foods: home.foods, initialName: name, barcode: barcode,
        onSaved: { _, _ in if !path.isEmpty { path.removeLast() } },
        // Back to the meal, or the Library's sheet closes.
        onDeleted: { if path.isEmpty { done() } else { path.removeLast() } })
    }
  }
}

/// A logged meal opened from the day: the composer in its own sheet.
struct EditEntrySheet: View {
  let session: UserSession
  let home: FoodHome
  let entry: LoggedEntry
  let close: () -> Void
  @State private var path: [FoodRoute] = []

  private var live: LoggedEntry { home.entries.first { $0.id == entry.id } ?? entry }

  var body: some View {
    NavigationStack(path: $path) {
      ComposerView(
        session: session, home: home,
        spec: ComposeSpec(
          title: "Edit logged meal", name: entry.name,
          items: live.items.map { ComposerItem(logged: $0, in: live, food: home.food($0.foodId)) }, mode: .entry(id: entry.id)),
        path: $path, done: close
      )
      .closeButton(close)
      .navigationDestination(for: FoodRoute.self) { route in
        FoodRouteView(session: session, home: home, route: route, path: $path, done: close)
      }
    }
  }
}
