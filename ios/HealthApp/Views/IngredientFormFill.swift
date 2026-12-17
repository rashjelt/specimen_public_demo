// The ingredient form's fills, moved out of IngredientFormView.swift (size)
// with the barcode audit's fixes, 2026-11-16: the food tables' pick, the
// mix, a barcode's fetch (and taking it back on a new scan or ×), the paste
// box's lines, the names.
import HealthCore
import HealthData
import SwiftUI

extension IngredientFormView {
  /// "Use" on the mix screen: its values in place of every filled one (a
  /// single food's picks go), its sums into the empty fields, and the
  /// recipe kept to save; with the review switch on, to the paste box.
  func useMix(_ items: [RecipeItem], _ parts: [MixPart]) {
    recipe = items
    picks = [:]
    lastPick = nil
    profile = nil
    linked = []
    offer(FoodMix.fill(micros, parts: parts), macros: FoodMix.macros(parts).filter { emptyFields.contains($0.key) })
    filling = false
  }

  var emptyFields: Set<MacroKey> {
    Set(Field.allCases.filter { (vals[$0.rawValue] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }.map(\.macro))
  }

  /// A table food or a profile picked: the list's filled values worked out
  /// again, the form's own values kept (FoodTables.fill). A Fineli food
  /// brings its profile, if it has one, and its linked foods (step 2b).
  func pick(_ food: TableFood) {
    // A search result carries only its macros: read the whole food.
    guard let file = BundledFoodTables.file, let full = try? file.food(food.table, code: food.code) else { return }
    picks[food.table] = full
    lastPick = food.table
    fillNames(full.names)
    if food.table == .fineli {
      // One food in place of a mix: the mix's recipe goes with its values.
      recipe = nil
      profile = profiles.first { $0.food.code == food.code }
      let links = profile?.links ?? (try? file.links(fineli: food.code)) ?? [:]
      let r = FoodTables.gapPicks(picks.filter { $0.key != .fineli }.mapValues(\.code), auto: linked, links: links)
      linked = r.auto
      for t in [FoodTable.matvaretabellen, .usda] where picks[t]?.code != r.picks[t] {
        picks[t] = r.picks[t].flatMap { try? file.food(t, code: $0) }
      }
    } else {
      linked.remove(food.table)
    }
    fillFromPicks()
  }

  /// The picks' values into the list, and Fineli's kcal and macros into the
  /// empty fields (never a typed one); with the review switch on, both go
  /// to the paste box as lines with their source instead.
  private func fillFromPicks() {
    offer(
      FoodTables.fill(micros, picks: picks, profile: profile),
      macros: picks[.fineli].map { FoodTables.macroFill($0, empty: emptyFields) } ?? [:])
  }

  /// A fill's list and empty-field values: straight in, or as paste-box lines.
  private func offer(_ filled: [Micro], macros: [MacroKey: Double]) {
    if review {
      let lines = FoodTables.offered(filled, current: micros)
      let macroLines = FoodTables.macroLines(macros, source: FoodTable.fineli.label)
      paste = paste.offering(
        macroLines + lines.map(\.line), micros: Dictionary(lines.map { ($0.line, $0.micro) }, uniquingKeysWith: { a, _ in a }),
        macroLines: Set(macroLines))
    } else {
      micros = filled
      for (k, v) in macros { put(k.rawValue, v) }
    }
  }

  // MARK: A barcode's fetch

  /// A fetched product: its names into empty name fields, per 100 ml when
  /// it says so (a new ingredient whose g/ml switch wasn't touched), its
  /// ingredients matched for the mix, its label values into the empty
  /// fields (or the paste box with Settings → Food's barcode review on),
  /// the rest of its nutrients by OpenFoodFacts.place. Nothing typed is
  /// replaced. What it changed is kept (BarcodeFill), so a new scan or ×
  /// takes it back.
  func apply(_ p: OFFProduct) {
    let before = barcodeForm
    catalogBefore = catalogSource
    catalogSource = OpenFoodFacts.catalogSource
    if food == nil, !unitTouched, p.perMl { unit = "ml" }
    fillNames(FoodName(p.title ?? "", brand: p.brand))
    offMatch = (try? BundledFoodTables.file?.openFoodFactsLinks()).map { OpenFoodFacts.match(p, links: $0) }
    let emptyOfWhich = Set(Micros.ofWhichKeys.filter { (ofWhich[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty })
    let placed = OpenFoodFacts.place(p, empty: emptyFields, emptyOfWhich: emptyOfWhich, current: micros, review: reviewBarcode)
    let direct = OpenFoodFacts.split(placed.direct)
    for (k, v) in direct.macros { put(k.rawValue, v) }
    for m in direct.micros where Micros.isOfWhich(m.key) { fillOfWhich(m) }
    let list = direct.micros.filter { !Micros.isOfWhich($0.key) }
    let keys = Set(list.map(Micros.sameNutrient))
    if !list.isEmpty { micros = Micros.merge(micros.filter { !keys.contains(Micros.sameNutrient($0)) } + list) }
    if !placed.toReview.isEmpty {
      let review = OpenFoodFacts.split(placed.toReview)
      paste = paste.offering(placed.toReview.map(\.line), micros: review.offered, macroLines: review.macroLines)
    }
    fetched = p
    scanFill = BarcodeFill(before: before, after: barcodeForm)
    scanSummary = MicrosEditor.readSummary(direct.macros, direct.micros, lead: "From Open Food Facts")
  }

  /// A scan of another code, or ×: everything the last fetch put in this
  /// form and still as it left it goes back to what it was (BarcodeFill);
  /// what was typed or changed since stays. A saved ingredient's own values
  /// were never this form's fetch: × there removes the number only.
  func takeBackScan() {
    guard fetched != nil else { return }
    if let fill = scanFill {
      let back = fill.takenBack(from: barcodeForm)
      name = back.texts["name"] ?? ""
      brand = back.texts["brand"] ?? ""
      unit = back.texts["unit"] ?? unit
      for f in Field.allCases { vals[f.rawValue] = back.texts[f.rawValue] ?? "" }
      for k in Micros.ofWhichKeys { ofWhich[k] = back.texts["of:\(k)"] ?? "" }
      micros = back.micros
      let shown = Set(back.paste.components(separatedBy: "\n"))
      paste.text = back.paste
      paste.offered = paste.offered.filter { shown.contains($0.key) }
      paste.offeredMacros = paste.offeredMacros.filter(shown.contains)
    }
    filledOfWhich = filledOfWhich.filter { ofWhich[$0.key] == $0.value.text }
    backs = ReadBack.kept(backs, texts: vals.merging(ofWhich) { a, _ in a })
    catalogSource = catalogBefore
    offMatch = nil
    fetched = nil
    scanFill = nil
    scanSummary = nil
  }

  /// The texts, list and paste box a fetch can fill, for BarcodeFill.
  private var barcodeForm: BarcodeFill.Form {
    var texts = ["name": name, "brand": brand, "unit": unit]
    for f in Field.allCases { texts[f.rawValue] = vals[f.rawValue] ?? "" }
    for k in Micros.ofWhichKeys { texts["of:\(k)"] = ofWhich[k] ?? "" }
    return BarcodeFill.Form(texts: texts, micros: micros, paste: paste.text)
  }

  /// The grey lines under the Barcode row while this form holds a fetch:
  /// what it put in (not with the barcode review on: then it only offered),
  /// and the required fields still empty.
  var scanNotes: [String] {
    guard fetched != nil else { return [] }
    return [reviewBarcode ? nil : scanSummary, OpenFoodFacts.missing(emptyFields)].compactMap { $0 }
  }

  /// The orange line when the form's kcal and macros don't add up, while
  /// it holds a fetch; it goes once the numbers are corrected.
  var scanWarning: String? {
    guard let p = fetched else { return nil }
    let m = formMacros
    return OpenFoodFacts.energyCheck(
      kcal: m[.kcal], fat: m[.fat], carbs: m[.carbs], protein: m[.protein], fibre: number(Field.fiber.rawValue) ?? nil,
      polyols: p.nutriments["polyols"] ?? 0, alcohol: p.nutriments["alcohol"] ?? 0)
  }

  // MARK: The paste box and the names

  /// Added lines: the kcal and macros into their fields, the "of which"
  /// values into theirs, the list in place of the old.
  func took(_ r: PastedLines) {
    for (k, n) in r.macros { put(k.rawValue, n) }
    for m in r.ofWhich { fillOfWhich(m) }
    micros = r.micros
  }

  /// An "of which" value; a fetch's keeps its source to save.
  private func fillOfWhich(_ m: Micro) {
    put(m.key, m.amount)
    let text = ReadBack(m.amount).text
    filledOfWhich[m.key] = m.source.flatMap { $0 == OpenFoodFacts.source ? (text, $0) : nil }
  }

  /// A table's or a fetch's name and brand into the empty fields only.
  private func fillNames(_ n: FoodName) {
    if FoodNames.saved(name) == nil, let t = FoodNames.saved(n.name) { name = t }
    if FoodNames.saved(brand) == nil, let b = FoodNames.saved(n.brand) { brand = b }
  }
}
