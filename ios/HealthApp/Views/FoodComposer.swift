// Logging food (step 4a): the composer (meal name, ingredients with amounts,
// + Add ingredient, Total, the day's calories and protein after this meal)
// with its main action at the bottom right beside the meal's time (Log,
// Save, Save meal; `thumbAction`) and the other actions as cards (Log & update saved
// meal, Log & save as meal, Delete, Copy as JSON, Remove). Add to <day>: AddFoodSheet.swift;
// the parts: FoodComposerParts.swift; its items and routes: FoodRoutes.swift.
import HealthCore
import HealthData
import SwiftUI

/// Build or edit a meal: ingredients with amounts, live totals, the buttons.
struct ComposerView: View {
  let session: UserSession
  let home: FoodHome
  let spec: ComposeSpec
  @Binding var path: [FoodRoute]
  let done: () -> Void

  @State private var name: String
  @State private var items: [ComposerItem]
  @State private var picking: Bool
  @State private var q = ""
  /// The meal time shown before logging (today) or a logged meal's (nil = none).
  @State private var mealTime: Double?
  @State private var error: String?
  @Environment(\.dayMarks) private var marks
  /// Copy this meal as JSON's notice.
  @State private var copied: String?
  /// Ingredients before "+ New ingredient": the new one joins the meal.
  @State private var known: Set<String>?
  @State private var scanning = false
  /// A deleted ingredient's barcode scanned: the pop-up's.
  @State private var scannedDeleted: FoodItem?
  @FocusState private var focused: String?
  /// Where the list's visible part ends on screen (the ingredient search's).
  @State private var visibleBottom = CGFloat.infinity

  init(session: UserSession, home: FoodHome, spec: ComposeSpec, path: Binding<[FoodRoute]>, done: @escaping () -> Void) {
    self.session = session
    self.home = home
    self.spec = spec
    _path = path
    self.done = done
    _name = State(initialValue: spec.name)
    _items = State(initialValue: spec.items)
    _picking = State(initialValue: spec.items.isEmpty)
    switch spec.mode {
    case .log(let day, _):
      _mealTime = State(initialValue: day == home.today ? FoodDay.defaultMealTime(nowMs: Date().timeIntervalSince1970 * 1000, openEnd: home.nightOn) : nil)
    case .entry(let id):
      _mealTime = State(
        initialValue: home.entries.first(where: { $0.id == id })?.eatenAt.flatMap(Timestamp.parse).map { $0.timeIntervalSince1970 * 1000 })
    case .savedMeal:
      _mealTime = State(initialValue: nil)
    case .suggestion:
      _mealTime = State(initialValue: FoodDay.defaultMealTime(nowMs: Date().timeIntervalSince1970 * 1000, openEnd: home.nightOn))
    }
  }

  /// A new meal's list before its first ingredient: no actions yet.
  private var choosingFirst: Bool { items.isEmpty && picking }
  private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var valid: Bool {
    !cleanName.isEmpty && !items.isEmpty && items.allSatisfy { $0.parsedGrams > 0 && $0.parsedGrams < 10000 }
  }
  private var inputs: [MealItemInput] { items.map { MealItemInput(id: $0.id, foodId: $0.foodId, grams: $0.parsedGrams) } }
  private var changed: Bool {
    sig(cleanName, items.map { ($0.foodId, $0.parsedGrams) })
      != sig(spec.name.trimmingCharacters(in: .whitespacesAndNewlines), spec.items.map { ($0.foodId, $0.parsedGrams) })
  }
  private func sig(_ n: String, _ xs: [(String, Double)]) -> String { "\(n)|" + xs.map { "\($0.0):\($0.1)" }.joined(separator: ",") }
  private var totals: Macros {
    Nutrition.entryMacros(items.map { .init(grams: $0.parsedGrams > 0 ? $0.parsedGrams : 0, per100: $0.per100) })
  }

  var body: some View {
    ScrollViewReader { proxy in
      list(proxy)
    }
  }

  private func list(_ proxy: ScrollViewProxy) -> some View {
    CardList {
      if let error { Section { Text(error).foregroundStyle(.red) } }
      Section {
        // Bound to the focus so the keyboard's Done closes it (it did
        // nothing here before, your find 2026-11-12).
        TextField("Meal name", text: $name).font(.lg.weight(.semibold)).focused($focused, equals: "name")
      }
      if !items.isEmpty {
        Section {
          ForEach($items) { $item in
            let id = item.id
            HStack(spacing: 8) {
              Button {
                path.append(.ingredient(id: item.foodId, name: item.names.plain))
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  HStack(spacing: 6) {
                    Text(item.names.title).lineLimit(1)
                    if home.showMicrosMissing, !item.microsCovered { MicrosMissing() }
                  }
                  Text(
                    Nutrition.macroLine(
                      Nutrition.itemMacros(item.per100, grams: item.parsedGrams > 0 ? item.parsedGrams : 0), withFat: false)
                  )
                  .font(.xs)
                  .foregroundStyle(.secondary)
                  .monospacedDigit()
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              TextField("g", text: $item.grams)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .monospacedDigit()
                .frame(width: 76)
                .padding(.vertical, 8)
                .chipBackground(radius: 12)
                .focused($focused, equals: item.id)
                .accessibilityLabel("\(item.names.title) amount")
              Text(item.unit).font(.sm).foregroundStyle(.secondary).frame(width: 20, alignment: .leading)
              Button {
                remove(id)
              } label: {
                Image(systemName: "xmark").font(.sm.weight(.medium)).frame(width: 44, height: 44).contentShape(Rectangle())
              }
              .buttonStyle(.borderless)
              .foregroundStyle(.secondary)
              .padding(.trailing, -10)
              .accessibilityLabel("Remove \(item.names.title)")
            }
            // About 20% less space above and below the name than a card's
            // 14 pt (your ask, 2026-11-11). No swipe to delete: its drag
            // caught the sheet's pull down; ✕ removes.
            .rowPadding(8.5)
          }
          // Hold a row and drag it (your ask, 2026-11-11); saved in this order.
          .onMove { from, to in items.move(fromOffsets: from, toOffset: to) }
        } header: {
          CardFooter {
            Text("Tap an ingredient to edit its label values.")
          }
          .textCase(nil)
        }
      }
      if picking {
        IngredientPicker(
          home: home, q: $q, focus: $focused, onPick: add,
          onNew: {
            known = Set(home.foods.map(\.id))
            path.append(.ingredient(id: nil, name: $0))
          }, onScan: { scanning = true },
          onDone: { if !items.isEmpty { withAnimation(Motion.change) { picking = false } } },
          scroll: proxy, visibleBottom: $visibleBottom
        )
      } else {
        Section { Button("+ Add ingredient") { withAnimation(Motion.change) { picking = true } }.buttonStyle(.card) }.bareRow()
      }
      if !items.isEmpty {
        // One block: Total, the macros, then the day after it.
        Section {
          VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
              Text("Total").font(.sm.weight(.medium)).foregroundStyle(.secondary)
              Spacer()
              Text("\(Format.metric(totals.kcal)) kcal").font(.xl.bold())
            }
            // The Finnish label's order (2026-11-13).
            HStack {
              Text("Fat \(Format.num(totals.fat, 1)) g")
              Spacer()
              Text("Carbs \(Format.num(totals.carbs, 1)) g")
              Spacer()
              Text("Protein \(Format.num(totals.protein, 1)) g")
            }
            .font(.sm)
            .foregroundStyle(.secondary)
            AfterMeal(home: home, spec: spec, meal: totals)
          }
          .monospacedDigit()
        }
      }
      // Nothing to act on before the first ingredient (faint disabled cards read as clutter).
      if !choosingFirst { moreActions }
    }
    // The list runs on behind the keyboard and the bar above it; its safe
    // area marks where they start.
    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY - $0.safeAreaInsets.bottom } action: {
      visibleBottom = $0
    }
    .inlineTitle(spec.title)
    .thumbAction(primary.label, disabled: primary.disabled, shown: !choosingFirst, action: primary.run) { timeControl }
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { focused = nil }
      }
    }
    .sheet(isPresented: $scanning) { BarcodeScannerSheet(close: { scanning = false }, found: scanned) }
    .ingredientTakenAlert($scannedDeleted) { f in
      do {
        try session.write { try $0.restoreSubstance(kind: "food", id: f.id) }
        add(f)
      } catch {
        self.error = "Couldn't save on this phone: \(error)"
      }
    }
    .onChange(of: home.foods) { _, foods in
      if let known, let made = foods.first(where: { !known.contains($0.id) }) {
        self.known = nil
        add(made)
      }
      // An ingredient edited here: its rows take the label Save keeps, the
      // new one unless this logged meal keeps its own (Only new logs).
      items = items.map { i in
        guard let f = foods.first(where: { $0.id == i.foodId }) else { return i }
        var x = i
        x.take(entry?.editLabel(foodId: f.id, food: f) ?? EditLabel(f))
        return x
      }
    }
  }

  private func add(_ f: FoodItem) {
    var item = ComposerItem(food: f)
    if let l = entry?.editLabel(foodId: f.id, food: f) { item.take(l) }
    withAnimation(Motion.change) {
      items.append(item)
      picking = false
    }
    if cleanName.isEmpty { name = f.title }
    q = ""
  }

  /// A scan: the user's own ingredient with that barcode joins the meal
  /// (an indexed lookup on the phone), a deleted one asks to be restored;
  /// otherwise the fetch starts now and the form opens and takes it over,
  /// and the new ingredient joins the meal once saved (the barcode audit).
  private func scanned(_ code: String) {
    if let f = try? session.read({ try $0.food(barcode: code) }) {
      if f.archived { return scannedDeleted = f }
      return add(f)
    }
    OpenFoodFactsFetch.start(code, userAgent: BarcodeRow.userAgent)
    known = Set(home.foods.map(\.id))
    path.append(.ingredient(id: nil, name: "", barcode: code))
  }

  private func remove(_ id: String) {
    withAnimation(Motion.change) { items.removeAll { $0.id == id } }
  }

  private var entry: LoggedEntry? {
    if case .entry(let id) = spec.mode { return home.entries.first { $0.id == id } }
    return nil
  }

  private var timeChanged: Bool {
    mealTime != entry?.eatenAt.flatMap(Timestamp.parse).map { $0.timeIntervalSince1970 * 1000 }
  }

  /// The screen's main action, at the bottom right (`thumbAction`).
  private var primary: (label: String, disabled: Bool, run: () -> Void) {
    switch spec.mode {
    case .log(let day, let mealId):
      return ("Log\(day == home.today ? "" : " to \(Format.dayLabel(day))")", !valid, { log(day: day, mealId: mealId, save: false) })
    case .entry(let id):
      let timeChanged = timeChanged
      return ("Save", !valid || (!changed && !timeChanged), { saveEntry(id: id, timeChanged: timeChanged) })
    case .savedMeal(let id):
      return (
        "Save meal", !valid || (id != nil && !changed),
        { act { try $0.saveMeal(id: id ?? UUID().uuidString.lowercased(), name: cleanName, items: inputs) } }
      )
    case .suggestion(let pick):
      return (
        "Log", !valid,
        {
          let fresh = items.map { MealItemInput(foodId: $0.foodId, grams: $0.parsedGrams) }
          marks.ask(day: home.today, logKinds) {
            act { db in
              try db.logSuggestedMeal(
                day: home.today, name: cleanName, mealId: pick.mealId, items: fresh,
                chosenTime: mealTime.map { Date(timeIntervalSince1970: $0 / 1000) }, nights: home.nights,
                suggestion: pick.accepted(home: home, name: cleanName, items: fresh))
            }
          }
        }
      )
    }
  }

  /// The meal's time, left of the main action: logging today, a logged
  /// meal (or + Add a time when it has none), a suggestion.
  @ViewBuilder private var timeControl: some View {
    switch spec.mode {
    case .log(let day, _):
      if day == home.today, let t = mealTime {
        MealTimeBar(ms: t, day: day, openEnd: home.nightOn) { mealTime = $0 }
      }
    case .entry:
      if let entry {
        if let t = mealTime {
          MealTimeBar(ms: t, day: entry.day, openEnd: home.nightOn && entry.day == home.today) { mealTime = $0 }
        } else {
          Button("+ Add a time") { mealTime = FoodDay.zonedToUtcMs(entry.day, 12, 0) }
            .font(.sm.weight(.medium))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .glassCapsule()
        }
      }
    case .suggestion:
      if let t = mealTime { MealTimeBar(ms: t, day: home.today, openEnd: home.nightOn) { mealTime = $0 } }
    case .savedMeal:
      EmptyView()
    }
  }

  /// The other actions, each its own card.
  @ViewBuilder private var moreActions: some View {
    switch spec.mode {
    case .log(let day, let mealId):
      if mealId == nil || changed {
        Section {
          if let mealId, changed {
            Button("Log & update saved meal") { log(day: day, mealId: mealId, save: true) }.disabled(!valid).padding(.vertical, 4)
          }
          if mealId == nil {
            Button("Log & save as meal") { log(day: day, mealId: nil, save: true) }.disabled(!valid).padding(.vertical, 4)
          }
        }
        .buttonStyle(.card)
        .bareRow()
      }
    case .entry(let id):
      Section {
        Button("Delete", role: .destructive) { act { try $0.deleteEntry(id: id) } }.padding(.vertical, 4)
        Button("Copy this meal as JSON") { copyMeal(id: id) }.padding(.vertical, 4)
        if let copied { CardFooter { Text(copied) }.padding(.horizontal, 16) }
      }
      .buttonStyle(.card)
      .bareRow()
    case .savedMeal(let id):
      if let id {
        Section {
          Button("Remove", role: .destructive) { act { try $0.setMealArchived(id: id, archived: true) } }
        }
        .buttonStyle(.card)
        .bareRow()
      }
    case .suggestion:
      EmptyView()
    }
  }

  private func log(day: String, mealId: String?, save: Bool) {
    // Logging saves fresh child ids; a saved meal's own rows keep theirs.
    let fresh = items.map { MealItemInput(foodId: $0.foodId, grams: $0.parsedGrams) }
    let chosen = day == home.today ? mealTime.map { Date(timeIntervalSince1970: $0 / 1000) } : nil
    marks.ask(day: day, logKinds) {
      act {
        try $0.logEntry(
          day: day, name: cleanName, mealId: mealId, items: fresh, chosenTime: chosen, saveAsMeal: save, nights: home.nights)
      }
    }
  }

  /// What the meal counts toward, for the question on a marked day.
  private var logKinds: LogKinds { .foodEntry(substances: items.map { home.food($0.foodId)?.substance }) }

  private func saveEntry(id: String, timeChanged: Bool) {
    // One save: a time outside the meal's day leaves its name and items too.
    let time: String?? = timeChanged ? .some(mealTime.map { Timestamp.iso(Date(timeIntervalSince1970: $0 / 1000)) }) : nil
    act { try $0.editEntry(id: id, name: cleanName, items: changed ? inputs : nil, eatenAt: time) }
  }

  /// The meal alone in the export's JSON.
  private func copyMeal(id: String) {
    guard let doc = try? session.exportMeal(id: id) else {
      copied = "Copy failed. Use Export in Food's ⋯ menu."
      return
    }
    UIPasteboard.general.string = Export.json(doc)
    copied = "Meal data copied as JSON ✓"
  }

  private func act(_ change: (LocalDatabase) throws -> Void) {
    do {
      try session.write(change)
      error = nil
      done()
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
    }
  }
}
