// An ingredient's label (step 4a): g or ml, name, kcal / fat / carbs /
// fiber / protein per 100 (the Finnish label's order, 2026-11-13), "of
// which" saturated / mono / poly / sugars,
// micronutrients (add one, or paste a label: its energy and macros go to
// the fields above, or add missing values from the bundled food tables: Food plan
// step 2a, FoodTablesSheet.swift; a mix of several foods, step 2c,
// FoodMixView.swift; a barcode, step 3, fills it from Open Food Facts:
// IngredientFormParts.swift), and the Supplement switch for an
// ingredient that can be one. Saved on the phone and sent (createFood /
// updateFood).
import HealthCore
import HealthData
import SwiftUI

struct IngredientFormView: View {
  let session: UserSession
  let food: FoodItem?
  /// Every food, for the name check (no two with one name).
  let foods: [FoodItem]
  let onSaved: (String, FoodLabel) -> Void
  /// Delete at the bottom of an existing one's form (nil: none).
  var onDeleted: (() -> Void)?

  /// In the Finnish label's order (Food plan step 1, 2026-11-13); every
  /// use is by key, so the order is only what the form shows.
  enum Field: String, CaseIterable {
    case kcal, fat, carbs, fiber, protein
    var label: String {
      switch self {
      case .kcal: "kcal"
      case .fat: "Fat g"
      case .carbs: "Carbs g"
      case .fiber: "Fiber g"
      case .protein: "Protein g"
      }
    }
    var required: Bool { [.kcal, .protein, .carbs].contains(self) }
    var macro: MacroKey { MacroKey(rawValue: rawValue)! }
  }

  /// The name (`foods.name`, English by default) and the brand (2026-11-16).
  @State var name: String
  @State var brand: String
  @State var unit: String
  @State var vals: [String: String]
  @State var ofWhich: [String: String]
  /// The number behind each field a save or a fill put in (keyed as `vals`
  /// and `ofWhich`): shown rounded, saved in full while left alone (`number`).
  @State var backs: [String: ReadBack]
  @State var micros: [Micro]
  @State var supplement: Bool
  /// With Supplement on: its Affects sleep and recovery and Show in Insights (2026-11-21).
  @State var switches: SupplementSwitchesDraft
  @State var error: String?
  @State var pastLogs: PastLogsSave?
  @State var deleting: FoodItem?
  /// The food tables' picks (step 2a), first those the saved values name.
  @State var picks: [FoodTable: TableFood] = [:]
  @State var needs: [String: Double] = [:]
  @State var filling = false
  /// The table of the latest pick in the sheet, whose "Differs from the
  /// label" warning the form shows once the sheet has closed.
  @State var lastPick: FoodTable?
  /// Step 2b: every profile (a few dozen), the one picked, the gap tables
  /// whose pick came with the Fineli food's link, and the paste box.
  @State var profiles: [FoodProfile] = []
  @State var profile: FoodProfile?
  @State var linked: Set<FoodTable> = []
  @State var paste = PasteBox()
  /// Step 2c: the mix's ingredients and grams, saved with the food.
  @State var recipe: [RecipeItem]?
  /// Step 3: the barcode as scanned, "openfoodfacts" once a fetch found
  /// the product, the "of which" texts a fetch filled (saved with its
  /// source while left as they were), and its ingredients against the
  /// tables.
  @State var barcode: String?
  @State var catalogSource: String?
  @State var filledOfWhich: [String: (text: String, source: String)] = [:]
  @State var offMatch: OFFMatch?
  /// The barcode audit (2026-11-16): the product this form fetched, what
  /// the fetch changed (taken back by a new scan or ×), the catalogue
  /// source before it, its "From Open Food Facts:" line, and whether the
  /// g/ml switch was touched (a fetch per 100 ml then leaves it).
  @State var fetched: OFFProduct?
  @State var scanFill: BarcodeFill?
  @State var catalogBefore: String?
  @State var scanSummary: String?
  @State var unitTouched = false
  private let lookUpAtStart: Bool
  @AppStorage(FoodSettings.reviewFill) var review = false
  @AppStorage(FoodSettings.reviewBarcode) var reviewBarcode = false
  /// The values as the form opened: an edit that leaves them (a new name)
  /// never asks about past logs, even where they don't read back exactly.
  private let shownValues: [String]

  init(
    session: UserSession, food: FoodItem?, foods: [FoodItem], initialName: String = "", barcode: String? = nil,
    onSaved: @escaping (String, FoodLabel) -> Void, onDeleted: (() -> Void)? = nil
  ) {
    self.session = session
    self.food = food
    self.foods = foods
    self.onSaved = onSaved
    self.onDeleted = onDeleted
    _name = State(initialValue: food?.name ?? initialName)
    _brand = State(initialValue: food?.brand ?? "")
    _unit = State(initialValue: food?.unit ?? "g")
    // Rounded for the eye; left alone, a save keeps each number and its source.
    let fields = IngredientFields.fields(food?.per100)
    let ofWhichFields = IngredientFields.ofWhichFields(food?.micros ?? [])
    let vals = fields.mapValues(\.text)
    let ofWhich = ofWhichFields.mapValues(\.text)
    let micros = (food?.micros ?? []).filter { !Micros.isOfWhich($0.key) }
    _vals = State(initialValue: vals)
    _ofWhich = State(initialValue: ofWhich)
    _backs = State(initialValue: fields.merging(ofWhichFields) { a, _ in a })
    _micros = State(initialValue: micros)
    _supplement = State(initialValue: food?.substance == "supplement")
    _switches = State(
      initialValue: SupplementSwitchesDraft(
        hours: food?.affectsSleepHours, halfLife: food?.halfLifeHours, sleepEffect: food?.sleepEffect,
        inInsights: food?.inInsights ?? true, saved: food != nil))
    _recipe = State(initialValue: food?.recipe)
    _barcode = State(initialValue: food?.barcode ?? barcode)
    _catalogSource = State(initialValue: food?.catalogSource)
    lookUpAtStart = food == nil && barcode != nil
    shownValues = Self.values(unit: food?.unit ?? "g", vals: vals, ofWhich: ofWhich, micros: micros)
  }

  private static func values(unit: String, vals: [String: String], ofWhich: [String: String], micros: [Micro]) -> [String] {
    [unit] + Field.allCases.map { vals[$0.rawValue] ?? "" } + Micros.ofWhichKeys.map { ofWhich[$0] ?? "" }
      + micros.map { "\($0.key) \($0.amount) \($0.unit)" }
  }

  var names: FoodName { FoodName(name, brand: brand) }

  /// Another food with this name and brand.
  private var duplicate: FoodItem? {
    FoodNames.duplicate(of: names, in: foods.map { ($0.id, $0.names) }, except: food?.id).flatMap { id in foods.first { $0.id == id } }
  }

  private static func key(_ n: FoodName) -> [String] { [n.name, n.brand ?? ""].map(FoodNames.key) }

  /// A new or changed name may not repeat another (2026-11-11). One
  /// already shared (made before the check) still saves its other edits.
  private var nameTaken: Bool {
    duplicate != nil && Self.key(names) != food.map { Self.key($0.names) }
  }

  private var valid: Bool {
    guard FoodNames.saved(name) != nil, !nameTaken else { return false }
    for f in Field.allCases {
      guard let v = number(f.rawValue) else { return false }
      guard let x = v else {
        if f.required { return false }
        continue
      }
      if !(x >= 0 && (f == .kcal ? x <= 900 : x <= 100)) { return false }
    }
    for k in Micros.ofWhichKeys {
      guard let v = number(k) else { return false }
      if let x = v, !(x >= 0 && x <= 100) { return false }
    }
    return !supplement || switches.error == nil
  }

  var body: some View {
    CardList {
      // Two cards: the label, then its micronutrients; the main action
      // sits at the bottom right (thumbAction).
      Section {
        HStack {
          // A setting row as the others (label, control): the screen's title
          // already says New or Edit ingredient, so the row names only the unit,
          // which follows the control ("Per 100 ml").
          Text("Per 100 \(unit)").font(.base).foregroundStyle(.secondary)
          Spacer()
          WebSegmented(selection: Binding(get: { unit }, set: { unit = $0; unitTouched = true }), options: [("g", "g"), ("ml", "ml")], inCard: true).frame(width: 104)
        }
        .formRow(top: 12)
        ForEach([("Name", $name), ("Brand", $brand)], id: \.0) { label, text in
          TextField(label, text: text)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .chipBackground(radius: 12)
            .formRow()
        }
        if let duplicate {
          Text(Self.taken(duplicate)).font(.sm).foregroundStyle(.secondary).formRow()
        }
        BarcodeRow(
          session: session, foodId: food?.id, code: $barcode, lookUpAtStart: lookUpAtStart, notes: scanNotes, warning: scanWarning,
          onProduct: apply, onTakeBack: takeBackScan)
        HStack(spacing: 6) {
          ForEach(Field.allCases, id: \.self) { f in
            NumberField(label: f.label, placeholder: f.required ? "" : "–", text: binding(f.rawValue))
          }
        }
        .formRow()
        VStack(alignment: .leading, spacing: 4) {
          Text("Of which (optional)").font(.tiny).foregroundStyle(.secondary)
          HStack(spacing: 6) {
            ForEach(Micros.ofWhichKeys, id: \.self) { k in
              NumberField(
                label: Micros.ofWhichLabels[k] ?? k, placeholder: "–",
                text: Binding(get: { ofWhich[k] ?? "" }, set: { ofWhich[k] = $0 }))
            }
          }
        }
        // The card's padding in its last row: a short spacer row of its own
        // is lower than the card's corner radius and squares the corners.
        .formRow(bottom: 12)
      }
      // Micronutrients on a card of their own (your pick, 2026-11-26); the
      // Supplement switch stays after them, as before.
      Section {
        MicrosEditor(
          unit: unit, micros: $micros, paste: $paste, check: FoodTables.checkLine(picks, needs: needs),
          warning: lastPick.flatMap { picks[$0] }.flatMap { FoodTables.macroWarning($0, form: formMacros) },
          onFill: { filling = true },
          onPasted: took)
        if let error { Text(error).font(.sm).foregroundStyle(.red).formRow() }
        if canSwitch {
          VStack(spacing: 12) {
            Divider()
            // No animation: its switches open inside this row (Motion.appear).
            Toggle(isOn: $supplement) {
              VStack(alignment: .leading, spacing: 2) {
                Text("Supplement").font(.base)
                Text(
                  "E.g. creatine. Counts as having its micronutrients and shows on Substances; still logged by weight in meals."
                )
                .font(.xs)
                .foregroundStyle(.primary.opacity(0.7))
              }
            }
            if supplement {
              SupplementSwitchesRows(draft: $switches, late: food.map { (session, $0.name) }).transition(Motion.appear)
            }
          }
          .formRow(top: 8, bottom: 12)
        } else {
          // The card's padding under its last row.
          Color.clear.frame(height: 10).formRow(top: 0, bottom: 0)
        }
      }
      if let food, !food.archived, onDeleted != nil {
        Section {
          Button("Delete", role: .destructive) { deleting = food }.padding(.vertical, 4)
        }
        .buttonStyle(.card)
        .bareRow()
      }
    }
    .inlineTitle(food == nil ? "New ingredient" : "Edit ingredient")
    .thumbAction("Save", disabled: !valid, action: save)
    .pastLogsQuestion($pastLogs)
    .sheet(isPresented: $filling) {
      FoodTablesSheet(
        name: names.plain, form: formMacros, picks: picks, profiles: profiles,
        mix: MixInput(
          label: mixLabel, form: formMacros, recipe: recipe ?? offMatch?.recipe ?? [], fromBarcode: recipe == nil ? offMatch : nil,
          use: useMix),
        suggested: offMatch?.suggested, pick: pick
      ) { filling = false }
    }
    .task {
      // The foods an earlier fill picked, so the Check: line and a new
      // pick work from them; a lookup by ID each.
      if let file = BundledFoodTables.file {
        for (t, code) in FoodTables.picked(micros) where picks[t] == nil { picks[t] = try? file.food(t, code: code) }
        profiles = (try? file.profiles()) ?? []
        profile = FoodTables.profileId(micros).flatMap { id in profiles.first { $0.id == id } }
      }
      needs = (try? session.read { try $0.dailyNeeds(now: Date()) }) ?? [:]
    }
    .ingredientDeleteDialog($deleting, session: session, error: $error) { onDeleted?() }
    // A field that shows anything else than its saved or filled number
    // loses it, so a number typed back is saved as typed.
    .onChange(of: vals) { backs = ReadBack.kept(backs, texts: vals) }
    .onChange(of: ofWhich) { backs = ReadBack.kept(backs, texts: ofWhich) }
  }

  /// The form's kcal, fat, carbs and protein, for ranking and the warning.
  var formMacros: [MacroKey: Double] {
    var out: [MacroKey: Double] = [:]
    for f in [Field.kcal, .fat, .carbs, .protein] { if let v = number(f.rawValue) ?? nil { out[f.macro] = v } }
    return out
  }

  /// The label values a mix is fitted to: the fields with a number, and
  /// salt from a sodium value of the form's own (not a fill's).
  private var mixLabel: [FoodMix.Target: Double] {
    var out: [FoodMix.Target: Double] = [:]
    for (k, t) in [(MacroKey.kcal, FoodMix.Target.kcal), (.fat, .fat), (.carbs, .carbs), (.fiber, .fiber), (.protein, .protein)] {
      if let v = number(k.rawValue) ?? nil { out[t] = v }
    }
    if let v = number("saturated_fat") ?? nil { out[.saturated] = v }
    if let v = number("sugars") ?? nil { out[.sugars] = v }
    if let na = micros.first(where: { $0.key == "sodium" && !FoodTables.isFilled($0.source) }),
      let mg = Micros.convert(na.amount, from: na.unit, to: "mg")
    {
      out[.salt] = FoodMix.saltG(sodiumMg: mg)
    }
    return out
  }

  private func binding(_ key: String) -> Binding<String> {
    Binding(get: { vals[key] ?? "" }, set: { vals[key] = $0 })
  }

  private func save() {
    guard valid else { return }
    func v(_ f: Field) -> Double? { number(f.rawValue) ?? nil }
    let ofWhichMicros = IngredientFields.ofWhichMicros(ofWhich, backs: backs, filled: filledOfWhich, saved: food?.micros ?? [])
    let label = FoodLabel(
      name: name.trimmingCharacters(in: .whitespaces), unit: unit,
      per100: Per100(kcal: v(.kcal) ?? 0, protein: v(.protein) ?? 0, carbs: v(.carbs) ?? 0, fat: v(.fat) ?? 0, fiber: v(.fiber)),
      defaultGrams: food?.defaultGrams, micros: Micros.merge(micros.filter { !Micros.isOfWhich($0.key) } + ofWhichMicros),
      substance: canSwitch ? (supplement ? "supplement" : nil) : food?.substance, abv: food?.abv, serving: food?.serving,
      kcalAuto: food?.kcalAuto ?? false, recipe: recipe, barcode: barcode, catalogSource: catalogSource,
      brand: FoodNames.saved(brand))
    // The ingredient and its switches in one save: a failure keeps neither.
    let save = { (fixPast: Bool) in
      do {
        let id = try session.write {
          try $0.saveIngredient(id: food?.id, label: label, fixPast: fixPast, switches: supplement ? switches.changed : nil)
        }
        onSaved(id, label)
      } catch {
        self.error = "Couldn't save on this phone: \(error)"
      }
    }
    guard let food else { return save(true) }
    let edited = Self.values(unit: unit, vals: vals, ofWhich: ofWhich, micros: micros) != shownValues
    PastLogsSave.ask(
      if: edited && (try? session.read { try $0.editChangesPastLogs(foodId: food.id, label: label) }) == true, $pastLogs, save)
  }
}
