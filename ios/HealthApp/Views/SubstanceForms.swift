// Substances → Library's edit cards (SubstanceLibraryView.swift lists the
// items): a drink or caffeine with calories per 100 ml, and a calorie-free
// item with what one tap logs and its strength.
import HealthCore
import HealthData
import SwiftUI

// MARK: - Forms

/// Empty → .some(nil); a number → .some(x); anything else → nil.
private func parsed(_ s: String) -> Double?? {
  let t = s.trimmingCharacters(in: .whitespaces)
  if t.isEmpty { return .some(nil) }
  return Format.parseDecimal(t).map { .some($0) } ?? nil
}

private func inRange(_ v: Double??, _ lo: Double, _ hi: Double, required: Bool = false) -> Bool {
  guard let v else { return false }
  guard let x = v else { return !required }
  return x >= lo && x <= hi
}

/// A drink (or a caffeinated food with calories), per 100 ml like the
/// label, with what one serving holds shown as you type. kcal is worked
/// out from the ABV and carbs until you type your own.
struct SubstanceFoodForm: View {
  let session: UserSession
  let food: FoodItem?
  let substance: String
  let done: () -> Void
  @State private var name: String
  @State private var serving: String
  @State private var abv: String
  @State private var kcal: String
  @State private var carbs: String
  @State private var sugar: String
  @State private var caffeine: String
  /// No field of their own: kept from the item, or read from a pasted label.
  @State private var protein: Double
  @State private var fat: Double
  /// Other nutrients read from a pasted label, saved with the item.
  @State private var pastedMicros: [Micro] = []
  @State private var showPaste = false
  @State private var paste = ""
  @State private var pasteNote: String?
  @State private var pasteSkipped: [String] = []
  @State private var pasteTwice: [String] = []
  @State private var error: String?
  @State private var pastLogs: PastLogsSave?
  /// The label values as the form opened: an edit that leaves them never
  /// asks about past logs.
  private let shownValues: [String]
  /// The saved values (and pasted ones): shown rounded, kept in full while
  /// a field still shows them, so a save of the unchanged card saves the
  /// same numbers.
  @State private var backs: [String: ReadBack]

  init(session: UserSession, food: FoodItem?, substance: String, done: @escaping () -> Void) {
    self.session = session
    self.food = food
    self.substance = substance
    self.done = done
    let alcohol = substance == "alcohol"
    let backs = [
      "serving": ReadBack(food?.serving), "abv": ReadBack(food?.abv),
      "kcal": ReadBack(food.flatMap { f in alcohol && f.kcalAuto ? nil : f.per100.kcal }), "carbs": ReadBack(food?.per100.carbs),
      "sugars": ReadBack(Micros.amount(food?.micros ?? [], "sugars")),
      "caffeine": ReadBack(Micros.amount(food?.micros ?? [], "caffeine")),
    ]
    _backs = State(initialValue: backs)
    let shown = ["abv", "kcal", "carbs", "sugars", "caffeine"].map { backs[$0]!.text }
    _name = State(initialValue: food?.name ?? "")
    _serving = State(initialValue: food?.serving == nil ? "330" : backs["serving"]!.text)
    _abv = State(initialValue: shown[0])
    _kcal = State(initialValue: shown[1])
    _carbs = State(initialValue: shown[2])
    _sugar = State(initialValue: shown[3])
    _caffeine = State(initialValue: shown[4])
    _protein = State(initialValue: food?.per100.protein ?? 0)
    _fat = State(initialValue: food?.per100.fat ?? 0)
    shownValues = shown
  }

  var body: some View {
    let alcohol = substance == "alcohol"
    let full = { (key: String, text: String) in parsed(backs[key]?.saving(text) ?? text) }
    let v = (
      serving: full("serving", serving), abv: full("abv", abv), kcal: full("kcal", kcal), carbs: full("carbs", carbs),
      sugar: full("sugars", sugar), caffeine: full("caffeine", caffeine)
    )
    let autoKcal: Double? =
      alcohol && inRange(v.abv, 0, 100, required: true)
      ? Alcohol.drinkKcal100(abv: (v.abv ?? nil)!, carbs: (v.carbs ?? nil) ?? 0, protein: protein, fat: fat) : nil
    let kcal100 = (v.kcal ?? nil) ?? autoKcal
    let tooPrecise = alcohol ? LoggedInput.abvError(v.abv ?? nil) : nil
    let valid =
      tooPrecise == nil && !name.trimmingCharacters(in: .whitespaces).isEmpty && inRange(v.serving, 1, 5000, required: true)
      && (!alcohol || inRange(v.abv, 0, 100, required: true)) && inRange(v.kcal, 0, 900, required: !alcohol)
      && inRange(v.carbs, 0, 100) && inRange(v.sugar, 0, 100) && inRange(v.caffeine, 0, 1000) && kcal100 != nil
      && (alcohol || kcal100! > 0)
    let ml = (v.serving ?? nil)
    let per = { (x: Double?) -> Double? in x.flatMap { x in ml.map { x * $0 / 100 } } }
    let grams: Double? = alcohol ? (v.abv ?? nil).flatMap { a in ml.map { Alcohol.grams(ml: $0, abv: a) } } : nil
    CardList {
      Section {
        TextField(alcohol ? "Name, e.g. Ananaslonkero" : "Name, e.g. Energy drink", text: $name)
      } footer: {
        CardFooter {
          Text("Label values per 100 ml.")
        }
      }
      Section {
        number("Amount ml", $serving, placeholder: "330")
        if alcohol { number("ABV %", $abv, placeholder: "4.7") }
        number(alcohol ? "kcal (auto)" : "kcal", $kcal, placeholder: autoKcal.map { Format.kg($0) } ?? "–")
        number("Carbs g", $carbs)
        number("Sugar g", $sugar)
        number("Caffeine mg", $caffeine)
      } footer: {
        CardFooter {
          VStack(alignment: .leading, spacing: 6) {
            if let tooPrecise { Text(tooPrecise).foregroundStyle(.red) }
            Text(
              "One \(alcohol ? "drink" : "serving")\(ml.map { " (\(Format.metric($0)) ml)" } ?? ""): \(Format.metric(per(kcal100))) kcal\(grams.map { ", \(Format.num($0, 1)) g alcohol = \(Format.num(Alcohol.standardDrinks($0), 1)) std" } ?? "")\((v.carbs ?? nil).flatMap { c in per(c).map { ", \(Format.num($0, 0)) g carbs" } } ?? "")\((v.caffeine ?? nil).flatMap { c in c > 0 ? per(c).map { ", \(Format.metric($0)) mg caffeine" } : nil } ?? "")"
            )
            .monospacedDigit()
            if alcohol {
              Text("Leave kcal empty to work it out: 7 kcal per g of alcohol + carbs. Cans over 1.2 % rarely print kcal.")
            } else if kcal100 == 0 {
              Text("No calories? Add it as calorie-free caffeine instead (black coffee, pills).")
            }
          }
        }
      }
      if !alcohol { pasteSection }
      if let error { Section { Text(error).foregroundStyle(.red) } }
    }
    .inlineTitle("\(food == nil ? "New" : "Edit") \(alcohol ? "drink" : "caffeine with calories")")
    .sheetButtons(
      cancel: SheetButton("Cancel", action: done),
      confirm: SheetButton("Save", disabled: !valid) { save(v.serving, v.abv, v.carbs, v.sugar, v.caffeine, v.kcal, kcal100, protein, fat) })
    .pastLogsQuestion($pastLogs)
    .onChange(of: fieldTexts) { backs = ReadBack.kept(backs, texts: fieldTexts) }
  }

  /// The fields' texts, keyed as `backs`.
  private var fieldTexts: [String: String] {
    ["serving": serving, "abv": abv, "kcal": kcal, "carbs": carbs, "sugars": sugar, "caffeine": caffeine]
  }

  private func number(_ label: String, _ value: Binding<String>, placeholder: String = "–") -> some View {
    DecimalFieldRow(title: label, text: value, placeholder: placeholder, width: 120)
  }

  /// A pasted label (per 100 ml) fills the fields it reads, overwriting
  /// them; lines it can't read stay in the box to fix.
  @ViewBuilder private var pasteSection: some View {
    Section {
      if showPaste {
        TextEditor(text: $paste).font(.sm).frame(minHeight: 110)
        Button("Add pasted lines", action: addPasted).disabled(paste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if let pasteNote { Text(pasteNote).font(.xs).foregroundStyle(.secondary) }
        let unread = pasteSkipped.count - pasteTwice.count
        if unread > 0 {
          Text("Couldn't read \(unread) line\(unread > 1 ? "s" : "") — left in the box to fix.").font(.xs).foregroundStyle(.red)
        }
        if !pasteTwice.isEmpty {
          Text("Listed twice: \(pasteTwice.joined(separator: ", ")) — left in the box to fix.").font(.xs).foregroundStyle(.red)
        }
      } else {
        Button("+ Paste nutrients from the label") { withAnimation(Motion.change) { showPaste = true } }
      }
    } footer: {
      CardFooter {
        if showPaste {
          Text("Per 100 ml, one nutrient per line (e.g. Energy 46 kcal, Caffeine 32 mg). Fills the fields above.")
        }
      }
    }
  }

  private func addPasted() {
    // Shown rounded, saved as pasted.
    let r = FoodTables.caffeineFoodPaste(paste)
    for (key, back) in r.fields { backs[key] = back }
    if let b = r.fields["kcal"] { kcal = b.text }
    if let p = r.protein { protein = p }
    if let b = r.fields["carbs"] { carbs = b.text }
    if let f = r.fat { fat = f }
    if let b = r.fields["sugars"] { sugar = b.text }
    if let b = r.fields["caffeine"] { caffeine = b.text }
    let keys = Set(r.others.map(Micros.sameNutrient))
    pastedMicros = Micros.merge(pastedMicros.filter { !keys.contains(Micros.sameNutrient($0)) } + r.others)
    pasteSkipped = r.label.skipped
    pasteTwice = r.label.twice
    paste = r.label.skipped.joined(separator: "\n")
    pasteNote = r.read.isEmpty ? nil : "Read: \(r.read.joined(separator: ", "))."
  }

  private func save(
    _ serving: Double??, _ abv: Double??, _ carbs: Double??, _ sugar: Double??, _ caffeine: Double??, _ kcal: Double??,
    _ kcal100: Double?, _ protein: Double, _ fat: Double
  ) {
    let alcohol = substance == "alcohol"
    guard let ml = serving ?? nil, let k = kcal100 else { return }
    let pastedKeys = Set(pastedMicros.map(Micros.sameNutrient))
    let kept =
      (food?.micros ?? []).filter { $0.key != "sugars" && $0.key != "caffeine" && !pastedKeys.contains(Micros.sameNutrient($0)) }
      + pastedMicros
    var extra: [Micro] = []
    if let s = sugar ?? nil, let m = Micros.make("sugars", s, "g") { extra.append(m) }
    if let c = caffeine ?? nil, c > 0, let m = Micros.make("caffeine", c, "mg") { extra.append(m) }
    // A typed kcal is saved as typed; one worked out from the ABV (no kcal
    // typed) stays to 0.1, as before (docs/audit-save-failures-plan.md step 3).
    let input = SubstanceFoodInput(
      id: food?.id ?? UUID().uuidString.lowercased(), substance: substance, name: name.trimmingCharacters(in: .whitespaces),
      serving: ml, abv: alcohol ? (abv ?? nil) : nil, kcal100: (kcal ?? nil) ?? jsRound(k * 10) / 10,
      kcalAuto: alcohol && (kcal ?? nil) == nil,
      protein100: protein, carbs100: (carbs ?? nil) ?? 0, fat100: fat, micros: Micros.merge(kept + extra))
    let edited =
      [self.abv, self.kcal, self.carbs, self.sugar, self.caffeine] != shownValues || !pastedMicros.isEmpty
      || protein != (food?.per100.protein ?? 0) || fat != (food?.per100.fat ?? 0)
    PastLogsSave.ask(if: edited && (try? session.read { try $0.editChangesPastLogs(input) }) == true, $pastLogs) { fixPast in
      do {
        try session.write { try $0.saveSubstanceFood(input, fixPast: fixPast) }
        done()
      } catch {
        self.error = "Couldn't save on this phone: \(error)"
      }
    }
  }
}

/// A calorie-free item: what one tap logs and its strength as printed (mg
/// per pouch or cigarette, mg/ml or % for a vape; caffeine mg per unit). A
/// caffeine item in "mg" asks for the amount each time.
struct IntakeProductForm: View {
  @Environment(\.accent) private var accent
  let session: UserSession
  let product: IntakeProduct?
  let substance: String
  let done: () -> Void
  @State private var name: String
  @State private var unit: String
  @State private var strength: String
  @State private var strengthUnit: String
  @State private var showLabel: Bool
  @State private var label: String
  /// A nicotine product's Late within hours as typed (empty = the default).
  @State private var lateWithin: String
  @State private var error: String?
  @State private var pastLogs: PastLogsSave?
  /// Unit, strength and label as the form opened: an edit that leaves them
  /// never asks about past logs.
  private let shownValues: [String]
  /// The saved label lines: shown rounded, each kept in full while shown.
  @State private var savedLabel: LabelReadBack

  static func suggestions(_ substance: String) -> [String] {
    substance == "caffeine" ? ["cup", "can", "pill", "mg"] : ["cigarette", "pouch", "session"]
  }

  init(session: UserSession, product: IntakeProduct?, substance: String, done: @escaping () -> Void) {
    self.session = session
    self.product = product
    self.substance = substance
    self.done = done
    _name = State(initialValue: product?.name ?? "")
    let nutrients = (product?.content ?? []).filter { $0.key != "caffeine" && $0.key != "nicotine" }
    let savedLabel = LabelReadBack(nutrients)
    _savedLabel = State(initialValue: savedLabel)
    let shown = [
      product?.unit ?? Self.suggestions(substance)[0], product?.strength.map(LoggedInput.strengthText) ?? "",
      product?.strengthUnit ?? "mg", savedLabel.text,
    ]
    _unit = State(initialValue: shown[0])
    _strength = State(initialValue: shown[1])
    _strengthUnit = State(initialValue: shown[2])
    _showLabel = State(initialValue: !nutrients.isEmpty)
    _label = State(initialValue: shown[3])
    _lateWithin = State(initialValue: product?.affectsSleepHours.map(Format.kg) ?? "")
    shownValues = shown
  }

  var body: some View {
    let caffeine = substance == "caffeine"
    let parsedLabel = supplementLabel(caffeine && showLabel ? savedLabel.saving(label) : "")
    let labelMicros = parsedLabel.micros
    let u = unit.trimmingCharacters(in: .whitespaces)
    let typedMg = caffeine && u == Intake.mgUnit
    let s: Double?? = typedMg ? .some(nil) : parsed(strength)
    let sUnit = caffeine ? "mg" : strengthUnit
    let tooPrecise = LoggedInput.strengthError(s ?? nil)
    let nicotine = substance == "nicotine"
    let late = nicotine ? NicotineLateWithinSection.typed(lateWithin) : (value: nil, error: nil)
    let valid =
      !name.trimmingCharacters(in: .whitespaces).isEmpty && !u.isEmpty && inRange(s, 0, sUnit == "%" ? 100 : 1000)
      && tooPrecise == nil && parsedLabel.skipped.isEmpty && late.error == nil
    CardList {
      Section {
        TextField(caffeine ? "Name, e.g. Espresso" : "Name, e.g. ZYN 6 mg", text: $name)
      }
      Section {
        HStack {
          Text("One tap logs one")
          Spacer()
          TextField("unit", text: $unit)
            .multilineTextAlignment(.trailing)
            .textInputAutocapitalization(.never)
            .frame(maxWidth: 140)
        }
        HStack(spacing: 8) {
          ForEach(Self.suggestions(substance), id: \.self) { x in
            Button(x) { unit = x }
              .buttonStyle(.chip)
              .font(.xs)
              .tint(u == x ? accent : .secondary)
          }
        }
        if typedMg {
          Text("You type the mg each time.").foregroundStyle(.secondary)
        } else {
          HStack {
            Text(caffeine ? "Caffeine mg per \(u.isEmpty ? "unit" : u)" : "Strength (optional)")
            Spacer()
            TextField("–", text: $strength)
              .keyboardType(.decimalPad)
              .multilineTextAlignment(.trailing)
              .frame(maxWidth: 90)
              .monospacedDigit()
            if !caffeine {
              Picker("Unit", selection: $strengthUnit) {
                ForEach(["mg", "mg/ml", "%"], id: \.self) { Text($0) }
              }
              .labelsHidden()
              .fixedSize()
            }
          }
        }
      } footer: {
        CardFooter {
          VStack(alignment: .leading, spacing: 6) {
            if let tooPrecise { Text(tooPrecise).foregroundStyle(.red) }
            if !caffeine {
              Text(
                "mg per \(u.isEmpty ? "unit" : u) for pouches and cigarettes (from the can); mg/ml or % for a vape's liquid. A vape session is \(Intake.vapeSessionPuffs) puffs, about what one cigarette takes. The analyses use the count; the strength is kept for the export."
              )
            }
          }
        }
      }
      if caffeine {
        Section {
          if showLabel {
            TextEditor(text: $label).frame(minHeight: 90)
            LabelLinesNote(skipped: parsedLabel.skipped, twice: parsedLabel.twice)
          } else {
            Button("+ Paste nutrients from the label") { withAnimation(Motion.change) { showLabel = true } }
          }
        } footer: {
          CardFooter {
            if showLabel {
              Text(
                "Nutrients in one \(u.isEmpty ? "unit" : u) from the label, one per line (e.g. Vitamin B6 2 mg). They count in Food's micronutrients; it isn't a food."
              )
            }
          }
        }
      }
      if nicotine { NicotineLateWithinSection(text: $lateWithin) }
      if let error { Section { Text(error).foregroundStyle(.red) } }
    }
    .inlineTitle("\(product == nil ? "New" : "Edit") \(caffeine ? "calorie-free caffeine" : "nicotine product")")
    .sheetButtons(
      cancel: SheetButton("Cancel", action: done),
      confirm: SheetButton("Save", disabled: !valid) {
        let st = s ?? nil
        let input = IntakeProductInput(
          id: product?.id ?? UUID().uuidString.lowercased(), substance: substance,
          name: name.trimmingCharacters(in: .whitespaces), unit: u,
          defaultDose: typedMg ? (product?.unit == Intake.mgUnit ? product!.defaultDose : 100) : 1, strength: st,
          strengthUnit: st == nil ? nil : sUnit, label: labelMicros, lateWithinHours: late.value)
        let edited = [unit, strength, strengthUnit, label] != shownValues
        PastLogsSave.ask(if: edited && (try? session.read { try $0.editChangesPastLogs(input) }) == true, $pastLogs) { fixPast in
          do {
            try session.write { try $0.saveIntakeProduct(input, fixPast: fixPast) }
            done()
          } catch {
            self.error = "Couldn't save on this phone: \(error)"
          }
        }
      })
    .pastLogsQuestion($pastLogs)
    .onChange(of: label) { savedLabel = savedLabel.kept(in: label) }
  }
}
