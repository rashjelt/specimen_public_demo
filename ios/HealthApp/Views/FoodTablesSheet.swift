// "Add missing values from food tables" (Food plan step 2a, 2026-11-13,
// named "Fill the rest from food tables" until 2026-11-16): search
// Fineli by Finnish or English name, pick a food, then optionally one from
// Matvaretabellen and one from USDA for the gaps. Each pick fills the
// ingredient's micronutrients at once (IngredientFormView.pick, by the rules
// in HealthCore/FoodTables.swift); the form's own values are never replaced.
// Step 2b: the matching profiles stand above the Fineli results; a profile
// or a Fineli food with links picks its Matvaretabellen and USDA foods too.
// Step 2c: "Mix of several foods" on top opens the mix (FoodMixView.swift).
// Step 3 (barcode): the product's mapped food listed first, "Suggested",
// never picked by itself; the mix row says how many ingredients the
// barcode's list brought.
// 2026-11-15: the search covers all three tables in one list, ranked by
// the form's kcal and macros together with the name (FoodTables.rank).
// Step 4 (2026-11-15): a pick in that list (a food, a profile, the
// suggested food) closes the sheet; a "Fill gaps from" pick comes back here.
import HealthCore
import HealthData
import SwiftUI

/// The tables bundled in the app (FoodTables.sqlite, scripts/food-tables.mts).
enum BundledFoodTables {
  static let file: FoodTablesFile? = Bundle.main.path(forResource: "FoodTables", ofType: "sqlite").flatMap {
    try? FoodTablesFile(path: $0)
  }

  /// docs/nutrition-data.md → Licensing and attribution.
  static let credit = "Nutrient data: THL Fineli (CC BY 4.0), Matvaretabellen (Mattilsynet, CC BY 4.0), USDA FoodData Central."
}

struct FoodTablesSheet: View {
  /// The ingredient's name, the Fineli search's first text.
  let name: String
  /// The form's kcal, fat, carbs and protein per 100: ranking and the warning.
  let form: [MacroKey: Double]
  let picks: [FoodTable: TableFood]
  /// Every profile; a pick of one is a pick of its Fineli food.
  let profiles: [FoodProfile]
  let mix: MixInput
  /// A barcode's single food (its category, or its only ingredient).
  let suggested: RecipeItem?
  let pick: (TableFood) -> Void
  let close: () -> Void

  /// The mix screen's place in the sheet's stack.
  private struct MixRoute: Hashable {}
  @State private var suggestion: TableFood?

  var body: some View {
    NavigationStack {
      // All three tables in one list (2026-11-15); a Matvaretabellen or USDA
      // food picked here is that table's pick, shown on its row below.
      TableSearch(
        table: .fineli, also: [.matvaretabellen, .usda], query: name, form: form, picked: picks[.fineli], profiles: profiles,
        suggested: suggestion, note: "Only missing values are added, nothing is replaced. Pick the closest food: its values are an estimate for this one.",
        pick: { f in
          pick(f)
          close()
        }
      ) {
        NavigationLink(value: MixRoute()) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Mix of several foods")
            if let n = mix.fromBarcode?.recipe.count, n >= 2 {
              Text("From the barcode: \(n) ingredients").font(.sm).foregroundStyle(.secondary)
            }
          }
        }
      } extra: {
        Section {
          ForEach([FoodTable.matvaretabellen, .usda], id: \.self) { t in
            NavigationLink(value: t) {
              VStack(alignment: .leading, spacing: 2) {
                Text("Fill gaps from \(t.label)")
                if let p = picks[t] {
                  Text(p.title).font(.sm)
                  PickedFood(food: p, form: form)
                }
              }
            }
          }
        }
      }
      .inlineTitle("Food tables")
      .closeButton(close)
      .navigationDestination(for: FoodTable.self) { t in
        // Fineli's English name, as the other tables have English names only.
        TableSearch(
          table: t, query: picks[.fineli].map(\.title) ?? name, form: form, picked: picks[t],
          profiles: [], pick: pick
        ) { EmptyView() } extra: { EmptyView() }
        .inlineTitle(t.label)
      }
      .navigationDestination(for: MixRoute.self) { _ in FoodMixView(input: mix, profiles: profiles) }
    }
    .task {
      if let s = suggested { suggestion = try? BundledFoodTables.file?.food(s.table, code: s.code) }
    }
  }
}

/// One table's search (or with `also`, several in one list ranked together,
/// each row naming its table): `lead` rows on top, the picked food, a
/// barcode's suggestion, the matches under it, the credit line at the foot.
/// A pick in a Matvaretabellen or USDA search (or with `leaveOnPick`, a
/// mix's new ingredient) goes back.
struct TableSearch<Lead: View, Extra: View>: View {
  let table: FoodTable
  let also: [FoodTable]
  let form: [MacroKey: Double]
  let picked: TableFood?
  let profiles: [FoodProfile]
  let suggested: TableFood?
  /// The main list's line on top, in the credit line's style (2026-11-16).
  let note: String?
  let leaveOnPick: Bool
  let pick: (TableFood) -> Void
  @ViewBuilder let lead: Lead
  @ViewBuilder let extra: Extra

  @Environment(\.dismiss) private var dismiss
  @State private var query: String
  @State private var results: [TableFood] = []
  @State private var searched = false
  /// After a pick the list folds away until the search text changes.
  @State private var listing: Bool

  init(
    table: FoodTable, also: [FoodTable] = [], query: String, form: [MacroKey: Double], picked: TableFood?,
    profiles: [FoodProfile], suggested: TableFood? = nil, note: String? = nil, leaveOnPick: Bool? = nil, pick: @escaping (TableFood) -> Void, @ViewBuilder lead: () -> Lead,
    @ViewBuilder extra: () -> Extra
  ) {
    self.table = table
    self.also = also
    self.form = form
    self.picked = picked
    self.profiles = profiles
    self.suggested = suggested
    self.note = note
    self.leaveOnPick = leaveOnPick ?? (table != .fineli)
    self.pick = pick
    self.lead = lead()
    self.extra = extra()
    _query = State(initialValue: query)
    _listing = State(initialValue: picked == nil)
  }

  var body: some View {
    CardList {
      if let note { Text(note).font(.xs).foregroundStyle(.secondary).bareRow() }
      if Lead.self != EmptyView.self { Section { lead } }
      if let picked {
        Section(heading: "Picked") {
          VStack(alignment: .leading, spacing: 2) {
            Text(picked.title).fontWeight(.medium)
            PickedFood(food: picked, form: form)
          }
        }
      }
      if listing {
        if let suggested, suggested != picked {
          Section(heading: "Suggested") { foodRow(suggested, title: suggested.title, table: !also.isEmpty) }
        }
        // A profile's food isn't listed again under the table's results.
        let shown = FoodTables.rankProfiles(profiles, query: query)
        let codes = Set(shown.map(\.food.code))
        if !shown.isEmpty {
          Section(heading: "Profiles") {
            ForEach(shown) { p in foodRow(p.food, title: p.title) }
          }
        }
        let found = results.filter { $0.table != .fineli || !codes.contains($0.code) }
        let none = searched && results.isEmpty && shown.isEmpty && !FoodTables.words(query).isEmpty
        if BundledFoodTables.file == nil || none {
          Section {
            if BundledFoodTables.file == nil {
              Text("The food tables are missing from this build.").foregroundStyle(.red)
            } else {
              Text(also.isEmpty ? "No \(table.label) food found." : "No food found in the tables.").foregroundStyle(.secondary)
            }
          }
        }
        if !found.isEmpty {
          Section { ForEach(found) { f in foodRow(f, title: f.title, table: !also.isEmpty) } }
        }
      }
      extra
      Text(BundledFoodTables.credit).font(.xs).foregroundStyle(.secondary).bareRow()
    }
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: also.isEmpty ? "Search \(table.label)" : "Search food tables")
    .onChange(of: query) { listing = true }
    .task(id: query) {
      // A moment's pause while typing; the search itself runs off the main thread.
      if searched { try? await Task.sleep(for: .milliseconds(150)) }
      guard !Task.isCancelled, let file = BundledFoodTables.file else { return }
      let (tables, q, form) = ([table] + also, query, form)
      let found = await Task.detached(priority: .userInitiated) {
        (try? file.search(tables, query: q, form: form)) ?? []
      }.value
      guard !Task.isCancelled else { return }
      results = found
      searched = true
    }
  }
}

extension TableSearch {
  /// A result or a profile: its name and "362 kcal, F 6.5, C 60, P 12 per
  /// 100 g", with `table` its table after: "…per 100 g, USDA", and ", close
  /// to the label" when it fits the form's values (FoodTables.rowLine).
  func foodRow(_ f: TableFood, title: String, table: Bool = false) -> some View {
    Button {
      pick(f)
      listing = false
      if leaveOnPick { dismiss() }
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).lineLimit(2)
        Text(FoodTables.rowLine(f, form: form, table: table)).font(.sm).foregroundStyle(.secondary).monospacedDigit()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// "362 kcal, F 6.5, C 60, P 12 per 100 g" and, when they differ, the warning.
private struct PickedFood: View {
  let food: TableFood
  let form: [MacroKey: Double]

  var body: some View {
    Text("\(food.macroLine) per 100 g").font(.sm).foregroundStyle(.secondary).monospacedDigit()
    if let warning = FoodTables.macroWarning(food, form: form) {
      Text(warning).font(.sm).foregroundStyle(.orange)
    }
  }
}
