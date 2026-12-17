// "Mix of several foods" (Food plan step 2c, 2026-11-13): a product's
// ingredients in label order, each a Fineli food with its grams per 100 g of
// product. The solver (HealthCore/FoodMix.swift) proposes the grams from the
// form's label values; a typed number is kept and the rest solved again.
// "Use" fills the ingredient like any fill (IngredientFormView.useMix): each
// ingredient by the one set of rules, scaled and summed.
// Step 3 (barcode): a scanned product's ingredient list opens as the rows,
// each from any table (Fineli, else Matvaretabellen, else USDA), a printed
// percentage as a typed number, and one grey line names what matched no
// food; "+ Add ingredient" searches all three tables.
import HealthCore
import HealthData
import SwiftUI

/// What the mix screen needs from the ingredient's form.
struct MixInput {
  /// The form's label values the solver fits (salt from its own sodium).
  let label: [FoodMix.Target: Double]
  /// The form's kcal, fat, carbs and protein, for the fit line.
  let form: [MacroKey: Double]
  /// The saved mix, reopened with its ingredients, else a barcode's.
  let recipe: [RecipeItem]
  /// The barcode's match when the rows come from it.
  let fromBarcode: OFFMatch?
  let use: ([RecipeItem], [MixPart]) -> Void
}

struct FoodMixView: View {
  let input: MixInput
  let profiles: [FoodProfile]

  private struct Row: Identifiable {
    let id = UUID()
    let food: TableFood
    /// What was typed; empty: the solver's number.
    var text = ""
  }

  @State private var rows: [Row] = []
  @State private var adding = false
  @State private var loaded = false

  /// Each row's typed number, by position.
  private var typed: [Int: Double] {
    var out: [Int: Double] = [:]
    for (i, r) in rows.enumerated() { if let v = Format.parseDecimal(r.text), v >= 0 { out[i] = v } }
    return out
  }

  /// The grams per 100 g each row stands for: typed, or solved (to 0.1 g).
  private var grams: [Double] {
    let fixed = typed
    let solved = FoodMix.solve(rows.map(\.food), label: input.label, fixed: fixed)
    return solved.indices.map { fixed[$0] ?? FoodMix.shown(solved[$0]) }
  }

  var body: some View {
    let grams = grams
    let parts = zip(rows, grams).map { MixPart(grams: $1, picks: [$0.food.table: $0.food]) }
    CardList {
      Section {
        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
          HStack(spacing: 8) {
            Text(row.food.title).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            NumberField(
              label: "g per 100 g", placeholder: input.label.isEmpty ? "–" : FoodTables.plain(grams[i]),
              text: Binding(
                get: { rows.first { $0.id == row.id }?.text ?? "" },
                set: { v in if let k = rows.firstIndex(where: { $0.id == row.id }) { rows[k].text = v } })
            )
            .frame(width: 84)
            Button {
              withAnimation(Motion.change) { rows.removeAll { $0.id == row.id } }
            } label: {
              Image(systemName: "xmark").font(.sm.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.trailing, -10)
            .accessibilityLabel("Remove \(row.food.title)")
          }
          .rowPadding(8.5)
        }
        // Hold a row and drag it into the label's order.
        .onMove { from, to in rows.move(fromOffsets: from, toOffset: to) }
        if let unmatched = input.fromBarcode?.unmatched, !unmatched.isEmpty {
          Text("Not matched: \(unmatched.joined(separator: ", "))").font(.sm).foregroundStyle(.secondary).formRow(top: 4)
        }
        Button {
          adding = true
        } label: {
          Text("+ Add ingredient")
            .font(.sm.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 20)
            .padding(.vertical, 8)
            .chipBackground(radius: 12)
        }
        .buttonStyle(.borderless)
        .formRow(top: 8)
        if !rows.isEmpty {
          VStack(alignment: .leading, spacing: 4) {
            Text("Sum: \(Format.amount(grams.reduce(0, +))) g per 100 g").font(.sm).monospacedDigit()
            if let warning = FoodMix.warning(FoodMix.macros(parts), form: input.form) {
              Text(warning).font(.sm).foregroundStyle(.orange)
            }
          }
          .formRow(top: 4, bottom: 10)
        }
      }
      Text(BundledFoodTables.credit).font(.xs).foregroundStyle(.secondary).bareRow()
    }
    .inlineTitle("Mix of several foods")
    .thumbAction("Use", disabled: rows.isEmpty, action: { use(grams) })
    .navigationDestination(isPresented: $adding) {
      TableSearch(
        table: .fineli, also: [.matvaretabellen, .usda], query: "", form: [:], picked: nil, profiles: profiles, leaveOnPick: true,
        pick: add
      ) {
        EmptyView()
      } extra: {
        EmptyView()
      }
      .inlineTitle("Add ingredient")
    }
    .task {
      // The saved mix, each food read whole from its table; a typed number as typed.
      guard !loaded, let file = BundledFoodTables.file else { return }
      loaded = true
      rows = input.recipe.compactMap { item in
        (try? file.food(item.table, code: item.code)).map { Row(food: $0, text: item.typed ? FoodTables.plain(item.grams) : "") }
      }
    }
  }

  /// A search result carries only its macros: the whole food is read.
  private func add(_ food: TableFood) {
    guard let file = BundledFoodTables.file, let full = try? file.food(food.table, code: food.code) else { return }
    rows.append(Row(food: full))
  }

  /// The recipe as confirmed, and each ingredient with its links and
  /// profile for the fill (a Fineli food's; another table's stands alone).
  private func use(_ grams: [Double]) {
    guard let file = BundledFoodTables.file else { return }
    let fixed = typed
    let recipe = zip(rows, grams).enumerated().map { i, pair in
      RecipeItem(table: pair.0.food.table, code: pair.0.food.code, grams: pair.1, typed: fixed[i] != nil)
    }
    let parts = zip(rows, grams).map { row, g -> MixPart in
      var picks: [FoodTable: TableFood] = [row.food.table: row.food]
      guard row.food.table == .fineli else { return MixPart(grams: g, picks: picks) }
      let profile = profiles.first { $0.food.code == row.food.code }
      let links = profile?.links ?? (try? file.links(fineli: row.food.code)) ?? [:]
      for (t, code) in links { picks[t] = try? file.food(t, code: code) }
      return MixPart(grams: g, picks: picks, profile: profile)
    }
    input.use(recipe, parts)
  }
}
