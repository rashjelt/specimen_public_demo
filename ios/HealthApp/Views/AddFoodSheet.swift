// Add to <day> (step 4a): search,
// + Build a meal from ingredients, saved meals with + to log as usual,
// ingredients with Edit. Moved out of FoodComposer.swift (size).
import HealthCore
import HealthData
import SwiftUI

/// Add to <day>: what to log.
struct AddFoodSheet: View {
  let session: UserSession
  let home: FoodHome
  let day: String
  let close: () -> Void
  @State private var path: [FoodRoute] = []
  @State private var q = ""
  @State private var error: String?
  @Environment(\.dayMarks) private var marks

  var body: some View {
    NavigationStack(path: $path) {
      let needle = q.trimmingCharacters(in: .whitespaces).lowercased()
      let meals = home.mealsByUse.filter { needle.isEmpty || $0.name.lowercased().contains(needle) }
      let foods = home.foodsByUse
        .filter { !$0.archived && $0.names.matches(needle) }
        .filter { !home.alcoholOnSubstances || $0.substance != "alcohol" }
        .prefix(40)
      CardList {
        if let error { Section { Text(error).foregroundStyle(.red) } }
        Section {
          Button("+ Build a meal from ingredients") {
            path.append(.compose(ComposeSpec(title: "New meal", name: "", items: [], mode: .log(day: day, mealId: nil))))
          }
          .buttonStyle(.card)
        }
        .bareRow()
        if !meals.isEmpty {
          Section {
            ForEach(meals) { m in
              HStack {
                Button {
                  path.append(
                    .compose(
                      ComposeSpec(title: "Log saved meal", name: m.name, items: home.items(of: m), mode: .log(day: day, mealId: m.id))))
                } label: {
                  VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                      Text(m.name).fontWeight(.medium).lineLimit(1)
                      if home.showMicrosMissing, m.items.contains(where: { home.food($0.foodId)?.microsCovered != true }) {
                        MicrosMissing()
                      }
                    }
                    Text(Nutrition.macroLine(home.macros(of: m), withFat: false))
                      .font(.sm)
                      .foregroundStyle(.secondary)
                      .monospacedDigit()
                  }
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                  quickLog(m)
                } label: {
                  Image(systemName: "plus")
                }
                .buttonStyle(.roundAccent)
                .accessibilityLabel("Log \(m.name) as usual")
              }
            }
          } header: {
            CardHeader {
              Text("Saved meals")
            }
          } footer: {
            CardFooter {
              Text("+ logs as usual, tap to change amounts first")
            }
          }
        }
        Section(heading: "Ingredients") {
          if foods.isEmpty {
            Text("No ingredients yet — build a meal and add them from their labels.").foregroundStyle(.secondary)
          }
          ForEach(Array(foods)) { f in
            HStack {
              Button {
                path.append(
                  .compose(ComposeSpec(title: "Log ingredient", name: f.title, items: [ComposerItem(food: f)], mode: .log(day: day, mealId: nil))))
              } label: {
                FoodLine(home: home, food: f, tagKinds: true).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              Button("Edit") { path.append(.ingredient(id: f.id, name: f.name)) }
                .buttonStyle(.borderless)
                .font(.sm.weight(.medium))
            }
          }
        }
      }
      .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search meals and ingredients")
      .inlineTitle("Add to \(day == home.today ? "today" : Format.dayLabel(day))")
      .closeButton(close)
      .navigationDestination(for: FoodRoute.self) { route in
        FoodRouteView(session: session, home: home, route: route, path: $path, done: close)
      }
    }
  }

  private func quickLog(_ m: SavedMeal) {
    marks.ask(day: day, .foodEntry(substances: m.items.map { home.food($0.foodId)?.substance })) {
      do {
        try session.write {
          try $0.logEntry(
            day: day, name: m.name, mealId: m.id, items: m.items.map { MealItemInput(foodId: $0.foodId, grams: $0.grams) })
        }
        close()
      } catch {
        self.error = "Couldn't log on this phone: \(error)"
      }
    }
  }
}

/// "Oats µ?   370 kcal, P 13.0 /100 g", the brand under the name.
struct FoodLine: View {
  let home: FoodHome
  let food: FoodItem
  var tagKinds = false

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(food.names.plain).lineLimit(1)
          if tagKinds, food.substance == "alcohol" || food.substance == "supplement" {
            Text(food.substance == "alcohol" ? "drink" : "supplement").font(.xs).foregroundStyle(.secondary)
          } else if home.showMicrosMissing, !food.microsCovered {
            MicrosMissing()
          }
        }
        BrandLine(brand: food.names.shownBrand)
      }
      Spacer()
      Text("\(Format.metric(food.per100.kcal)) kcal, P \(Format.num(food.per100.protein, 1)) /100 \(food.unit)")
        .font(.xs)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }
  }
}

/// An ingredient's brand on its own line under the name (2026-11-16), in
/// the rows that list ingredients; nothing when it has none.
struct BrandLine: View {
  let brand: String?

  var body: some View {
    if let brand { Text(brand).font(.xs).foregroundStyle(.secondary).lineLimit(1) }
  }
}
