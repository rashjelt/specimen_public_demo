// Food → Library and Food → Goals' targets (step 4a):
// saved meals and ingredients, searchable (tap to edit, Delete, Restore
// under Deleted), and the targets (deficit or surplus, daily protein,
// fixed daily calories).
import HealthCore
import HealthData
import SwiftUI

/// Watches Food's readout for a pushed screen. `first` is the opener's
/// copy: the screen is drawn with it as it slides in, instead of a spinner
/// until the readout has been read again (2026-11-12).
struct FoodLive<Content: View>: View {
  let session: UserSession
  @ViewBuilder let content: (FoodHome) -> Content
  @State private var home: FoodHome?

  init(session: UserSession, first: FoodHome? = nil, @ViewBuilder content: @escaping (FoodHome) -> Content) {
    self.session = session
    self.content = content
    _home = State(initialValue: first)
  }

  var body: some View {
    Group {
      if let home { content(home) } else { ProgressView() }
    }
    .task {
      // Every opener passes its copy: a stop keeps it and only logs (answer 1a).
      _ = await ReadoutFeed.run(session.readouts.foodHome(), name: "foodLive", hadValue: home != nil) { home = $0 }
    }
  }
}

/// A Food editor in its own sheet, with room to push an ingredient.
struct FoodEditorSheet: View {
  let session: UserSession
  var first: FoodHome?
  let route: FoodRoute
  let close: () -> Void
  @State private var path: [FoodRoute] = []

  var body: some View {
    NavigationStack(path: $path) {
      FoodLive(session: session, first: first) { home in
        FoodRouteView(session: session, home: home, route: route, path: $path, done: close)
          .navigationDestination(for: FoodRoute.self) { r in
            FoodRouteView(session: session, home: home, route: r, path: $path, done: close)
          }
      }
      .closeButton(close)
    }
  }
}

struct LibraryEdit: Identifiable {
  let id = UUID()
  /// The Library's copy when the editor was opened (`FoodLive.first`).
  let home: FoodHome
  let route: FoodRoute
}

extension View {
  /// "Delete Oats?": the Library's and the ingredient form's Delete (your
  /// ask, 2026-11-11). Archived on the server, off every supplement list;
  /// Restore under Deleted.
  func ingredientDeleteDialog(
    _ item: Binding<FoodItem?>, session: UserSession, error shown: Binding<String?>,
    deleted: @escaping () -> Void
  ) -> some View {
    confirmationDialog(
      item.wrappedValue.map { "Delete \($0.title)?" } ?? "",
      isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
      titleVisibility: .visible, presenting: item.wrappedValue
    ) { f in
      Button("Delete", role: .destructive) {
        do {
          try session.write { try $0.deleteSubstance(kind: "food", id: f.id) }
          shown.wrappedValue = nil
          deleted()
        } catch {
          shown.wrappedValue = "Couldn't save on this phone: \(error)"
        }
      }
    } message: { _ in
      Text("It's removed from your ingredients. Already logged and saved meals keep it. Restore it under Deleted in Library.")
    }
  }
}

struct FoodLibraryView: View {
  @Environment(\.accent) private var accent
  let session: UserSession
  var first: FoodHome?
  @State private var q = ""
  @State private var deletedOpen = false
  @State private var deleting: FoodItem?
  @State private var editing: LibraryEdit?
  @State private var error: String?

  var body: some View {
    FoodLive(session: session, first: first) { home in
      let needle = q.trimmingCharacters(in: .whitespaces).lowercased()
      let matches = { (name: String) in needle.isEmpty || name.lowercased().contains(needle) }
      let foods = home.foods.map { ($0, $0.title) }.sorted { $0.1.localizedCompare($1.1) == .orderedAscending }.map(\.0)
      let meals = home.meals.filter {
        !$0.archived && (matches($0.name) || $0.items.contains { home.food($0.foodId)?.names.matches(needle) == true })
      }
      let shown = foods.filter { !$0.archived && $0.names.matches(needle) }
      let deleted = foods.filter { $0.archived && $0.names.matches(needle) }
      CardList {
        if let error { Section { Text(error).foregroundStyle(.red) } }
        Section {
          if meals.isEmpty {
            Text(needle.isEmpty ? "No saved meals yet." : "No matching meals.").foregroundStyle(.secondary)
          }
          ForEach(meals) { m in
            Button {
              editing = LibraryEdit(
                home: home, route: .compose(ComposeSpec(title: "Edit saved meal", name: m.name, items: home.items(ofKeeping: m), mode: .savedMeal(id: m.id))))
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                  Text(m.name).fontWeight(.medium)
                  if home.showMicrosMissing, m.items.contains(where: { home.food($0.foodId)?.microsCovered != true }) { MicrosMissing() }
                }
                Text(Nutrition.macroLine(home.macros(of: m), withFat: false))
                  .font(.sm).foregroundStyle(.secondary).monospacedDigit()
                Text(
                  m.items.map { i in
                    "\(home.food(i.foodId)?.title ?? "?") \(Format.metric(i.grams)) \(home.food(i.foodId)?.unit ?? "g")"
                  }.joined(separator: ", ")
                )
                .font(.xs).foregroundStyle(.secondary).lineLimit(1)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        } header: {
          CardHeader {
            HStack {
              Text("Saved meals")
              Spacer()
              Button("+ New meal") {
                editing = LibraryEdit(home: home, route: .compose(ComposeSpec(title: "New saved meal", name: "", items: [], mode: .savedMeal(id: nil))))
              }
              .textCase(nil)
              .font(.sm.weight(.medium))
              // The header greys its text; an action is the accent (2026-11-19).
              .foregroundStyle(accent)
            }
          }
        }
        Section {
          if shown.isEmpty {
            Text(needle.isEmpty ? "No ingredients yet." : "No matching ingredients.").foregroundStyle(.secondary)
          }
          ForEach(shown) { f in ingredientRow(f, home: home) }
        } header: {
          CardHeader {
            HStack {
              Text("Ingredients (tap to edit)")
              Spacer()
              Button("+ New ingredient") { editing = LibraryEdit(home: home, route: .ingredient(id: nil, name: "")) }
                .textCase(nil)
                .font(.sm.weight(.medium))
                .foregroundStyle(accent)
            }
          }
        }
        // As Substances' library: Deleted at the bottom, Restore on each.
        if !deleted.isEmpty {
          Section {
            Button {
              Motion.toggle($deletedOpen)
            } label: {
              HStack {
                Text("Deleted").fontWeight(.medium)
                Spacer()
                Text("\(deleted.count)").foregroundStyle(.secondary).monospacedDigit()
                Chevron(open: deletedOpen)
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if deletedOpen { ForEach(deleted) { f in ingredientRow(f, home: home) } }
          }
        }
      }
      // Always shown, as on Add food: by default it hid until pulled down (2026-11-19).
      .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search meals and ingredients")
    }
    .navigationTitle("Library")
    .sheet(item: $editing) { e in FoodEditorSheet(session: session, first: e.home, route: e.route) { editing = nil } }
    .ingredientDeleteDialog($deleting, session: session, error: $error) {}
  }

  /// An ingredient: tap to edit; Delete, or Restore once deleted.
  private func ingredientRow(_ f: FoodItem, home: FoodHome) -> some View {
    HStack {
      Button {
        editing = LibraryEdit(home: home, route: .ingredient(id: f.id, name: f.name))
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(f.names.plain).lineLimit(1)
            if home.showMicrosMissing, !f.microsCovered { MicrosMissing() }
          }
          BrandLine(brand: f.names.shownBrand)
          Text(
            "\(Format.metric(f.per100.kcal)) kcal, P \(Format.num(f.per100.protein, 1)), C \(Format.num(f.per100.carbs, 1)), F \(Format.num(f.per100.fat, 1))\(f.per100.fiber.map { ", Fiber \(Format.num($0, 1))" } ?? "") /100 \(f.unit)"
          )
          .font(.xs).foregroundStyle(.secondary).monospacedDigit()
          if let fats = Micros.fatBreakdown(f.micros) {
            Text(fats).font(.xs).foregroundStyle(.secondary).monospacedDigit()
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(f.archived)
      .opacity(f.archived ? 0.5 : 1)
      if f.archived {
        Button("Restore") {
          do {
            try session.write { try $0.restoreSubstance(kind: "food", id: f.id) }
            error = nil
          } catch {
            self.error = "Couldn't save on this phone: \(error)"
          }
        }
        .buttonStyle(.borderless)
        .font(.sm.weight(.medium))
      } else {
        Button("Delete") { deleting = f }
          .buttonStyle(.borderless)
          .font(.sm.weight(.medium))
          .foregroundStyle(.red)
      }
    }
  }
}

extension FoodHome {
  /// A saved meal's rows with their own ids (an edit keeps them).
  func items(ofKeeping meal: SavedMeal) -> [ComposerItem] {
    meal.items.compactMap { i in food(i.foodId).map { ComposerItem(childId: i.id, food: $0, grams: i.grams) } }
  }
}

/// Food → Goals' targets: calorie deficit or surplus, protein and the
/// fixed-calorie fallback (FoodGoalViews.swift puts the goal breakdown above
/// them). The direction is picked and the amount typed: the number pad has
/// no minus key; deficit_kcal stores a surplus as a negative number.
struct TargetsForm: View {
  let session: UserSession
  let targets: FoodTargets
  let trendKg: Double?
  @State private var direction: Energy.GoalDirection
  @State private var amount: String
  @State private var daily: String
  @State private var protein: String
  @State private var saved = false
  @State private var error: String?

  init(session: UserSession, targets: FoodTargets, trendKg: Double?) {
    self.session = session
    self.targets = targets
    self.trendKg = trendKg
    _direction = State(initialValue: Energy.GoalDirection(deficit: Double(targets.deficitKcal)))
    _amount = State(initialValue: String(targets.deficitKcal == 0 ? FoodTargets.defaultDeficit : abs(targets.deficitKcal)))
    _daily = State(initialValue: targets.dailyKcal.map(String.init) ?? "")
    _protein = State(initialValue: targets.dailyProteinG.map(String.init) ?? "")
  }

  /// nil: empty; .some(nil): not a whole number. A decimal is refused, not
  /// rounded: what's entered is saved as entered.
  private func parse(_ s: String) -> Int?? {
    let t = s.trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return nil }
    return .some(Format.parseDecimal(t).flatMap { abs($0) < 1e9 && $0.truncatingRemainder(dividingBy: 1) == 0 ? Int($0) : nil })
  }

  var body: some View {
    let a = direction == .maintain ? .some(0) : parse(amount)
    let def = a.flatMap { $0 }.map { Int(direction.deficit(Double($0))) }
    let d = parse(daily)
    let p = parse(protein)
    let valid =
      (a.flatMap { $0 }.map { $0 >= 0 && $0 <= FoodTargets.maxDeficit } ?? false)
      && [d, p].allSatisfy { x in x == nil || (x!.map { $0 > 0 } ?? false) }
    let changed =
      def != targets.deficitKcal || (d ?? nil) != targets.dailyKcal || (p ?? nil) != targets.dailyProteinG
    Group {
      Section(heading: "Targets") {
        WebSegmented(
          selection: $direction, options: [(.deficit, "Deficit"), (.maintain, "Maintain"), (.surplus, "Surplus")], inCard: true)
        .accessibilityLabel("Calorie goal")
        if direction != .maintain {
          TargetRow(
            title: direction == .deficit ? "Deficit" : "Surplus",
            note: "\(direction == .deficit ? "below" : "above") maintenance, up to \(Format.metric(Double(FoodTargets.maxDeficit)))",
            unit: "kcal", text: $amount)
        }
        TargetRow(
          title: "Daily protein",
          note: trendKg.map { kg in
            let a = Nutrition.proteinDayGPerKg
            return "\(Format.num(a.low, 1))–\(Format.num(a.high, 1)) g/kg = \(Format.metric(kg * a.low))–\(Format.metric(kg * a.high)) g"
          }, unit: "g",
          text: $protein)
        TargetRow(title: "Fixed daily calories", note: "only until maintenance can be estimated", unit: "kcal", text: $daily)
        Button("Save targets") {
          do {
            try session.write {
              try $0.saveTargets(
                TargetsInput(dailyKcal: d ?? nil, dailyProteinG: p ?? nil, deficitKcal: def ?? FoodTargets.defaultDeficit))
            }
            error = nil
            saved = true
          } catch {
            self.error = "Couldn't save on this phone: \(error)"
          }
        }
        .buttonStyle(.accentFillInCard)
        .disabled(!valid || !changed)
        if let error { Text(error).foregroundStyle(.red) }
        if saved && !changed { Text("Saved ✓").foregroundStyle(.secondary).frame(maxWidth: .infinity) }
      }
    }
    .onChange(of: direction) { saved = false }
    .onChange(of: amount) { saved = false }
    .onChange(of: daily) { saved = false }
    .onChange(of: protein) { saved = false }
  }
}

struct TargetRow: View {
  let title: String
  let note: String?
  let unit: String
  @Binding var text: String

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        if let note { Text(note).font(.xs).foregroundStyle(.secondary) }
      }
      Spacer()
      TextField("", text: $text)
        .keyboardType(.numberPad)
        .multilineTextAlignment(.center)
        .monospacedDigit()
        .frame(width: 80)
        .padding(.vertical, 8)
        .chipBackground(radius: 10)
      Text(unit).font(.sm).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
    }
  }
}
