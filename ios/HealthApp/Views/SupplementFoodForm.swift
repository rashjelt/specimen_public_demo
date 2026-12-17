// A supplement with calories on its edit card. Split from
// SupplementEditorViews.swift (2026-11-26) to keep files small.
import HealthCore
import HealthData
import SwiftUI

/// A supplement with calories (fish oil, a gummy) is a food, typed per
/// dose like its label and stored per 100 g.
struct SupplementFoodForm<Lists: View>: View {
  let session: UserSession
  let food: FoodItem?
  let lists: Lists
  /// The editor's list and How often, saved with the item (nil: none).
  let listsToSave: SupplementLists?
  let cancel: () -> Void
  let saved: (ItemRef) -> Void
  @State private var name: String
  @State private var weight: String
  @State private var kcal: String
  @State private var fat: String
  @State private var protein: String
  @State private var carbs: String
  @State private var label: String
  @State private var error: String?
  @State private var pastLogs: PastLogsSave?
  @State private var switches: SupplementSwitchesDraft
  /// The dose's values as the form opened: an edit that leaves them (a new
  /// name) never asks about past logs, though per 100 g doesn't read back
  /// exactly.
  private let shownValues: [String]
  /// The dose's saved values and label lines (and pasted ones): shown
  /// rounded, kept in full while a field or line still shows them.
  @State private var backs: [String: ReadBack]
  @State private var savedLabel: LabelReadBack

  init(
    session: UserSession, food: FoodItem?, lists: Lists, listsToSave: SupplementLists?, cancel: @escaping () -> Void,
    saved: @escaping (ItemRef) -> Void
  ) {
    self.session = session
    self.food = food
    self.lists = lists
    self.listsToSave = listsToSave
    self.cancel = cancel
    self.saved = saved
    let w = food.map { Supplement.doseGrams($0) } ?? 1
    let dose = food.map {
      DoseLabel.of(
        kcal100: $0.per100.kcal, protein100: $0.per100.protein, carbs100: $0.per100.carbs, fat100: $0.per100.fat, micros: $0.micros,
        weightG: w)
    }
    // Per dose rounded for the eye; a field left alone saves its value in
    // full, so a save of the unchanged card saves the same per 100 g.
    let back = { (x: Double?) in ReadBack(x == 0 ? nil : x) }
    let backs = [
      "weight": ReadBack(w), "kcal": ReadBack(dose?.kcal), "fat": back(dose?.fat), "protein": back(dose?.protein),
      "carbs": back(dose?.carbs),
    ]
    let savedLabel = LabelReadBack(dose?.micros ?? [])
    _savedLabel = State(initialValue: savedLabel)
    _backs = State(initialValue: backs)
    let shown = ["weight", "kcal", "fat", "protein", "carbs"].map { backs[$0]!.text } + [savedLabel.text]
    _name = State(initialValue: food?.name ?? "")
    _weight = State(initialValue: shown[0])
    _kcal = State(initialValue: shown[1])
    _fat = State(initialValue: shown[2])
    _protein = State(initialValue: shown[3])
    _carbs = State(initialValue: shown[4])
    _label = State(initialValue: shown[5])
    _switches = State(
      initialValue: SupplementSwitchesDraft(
        hours: food?.affectsSleepHours, halfLife: food?.halfLifeHours, sleepEffect: food?.sleepEffect,
        inInsights: food?.inInsights ?? true, saved: food != nil))
    shownValues = shown
  }

  var body: some View {
    let full = { (key: String, text: String) in supplementParsed(backs[key]?.saving(text) ?? text) }
    let v = (
      weight: full("weight", weight), kcal: full("kcal", kcal), fat: full("fat", fat), protein: full("protein", protein),
      carbs: full("carbs", carbs)
    )
    let parsed = supplementLabel(savedLabel.saving(label))
    let n = name.trimmingCharacters(in: .whitespaces)
    let tooPrecise = LoggedInput.doseWeightError(v.weight ?? nil)
    let valid =
      !n.isEmpty && within(v.weight, 0.1, 100, required: true) && within(v.kcal, 0, 500, required: true)
      && within(v.fat, 0, 100) && within(v.protein, 0, 100) && within(v.carbs, 0, 100) && parsed.skipped.isEmpty
      && tooPrecise == nil && switches.error == nil && listsToSave?.ready != false
    CardList {
      Section {
        TextField("Name, e.g. Fish oil", text: $name)
      } footer: {
        CardFooter {
          Text("Type the values for one dose, as on the label.")
        }
      }
      Section {
        field("One dose g", $weight, placeholder: "1")
        field("kcal", $kcal)
        field("Fat g", $fat)
        field("Protein g", $protein)
        field("Carbs g", $carbs)
      } footer: {
        if let tooPrecise { CardFooter { Text(tooPrecise).foregroundStyle(.red) } }
      }
      Section {
        TextEditor(text: $label).frame(minHeight: 90)
          .onChange(of: label) { old, new in
            // Only a paste (more than one character at once), so a line
            // being typed ("Fat 0" on the way to 0.5) never jumps away.
            if new.count - old.count > 1 { takeMacroLines(new) }
          }
        LabelLinesNote(skipped: parsed.skipped, twice: parsed.twice)
      } header: {
        CardHeader {
          Text(
            "Nutrients in one dose from the label, one per line (e.g. Omega-3 0.6 g, Vitamin D 10 µg). Pasted energy, fat, protein and carbs lines fill the fields above."
          )
          .textCase(nil)
        }
      } footer: {
        CardFooter {
          VStack(alignment: .leading, spacing: 6) {
            Text(
              "One dose: \(Format.metric(v.kcal ?? nil)) kcal\(parsed.micros.isEmpty ? "" : ", " + parsed.micros.map { "\($0.name) \(Format.amount($0.amount)) \($0.unit)" }.joined(separator: ", "))"
            )
            .monospacedDigit()
            Text("Each tap logs one dose. The dose weight is only used to store the label per 100 g.")
          }
        }
      }
      Section { SupplementSwitchesRows(draft: $switches, late: food.map { (session, $0.name) }) }
      lists
      if let error { Section { Text(error).foregroundStyle(.red) } }
    }
    .inlineTitle("\(food == nil ? "New" : "Edit") supplement with calories")
    .navigationBarBackButtonHidden()
    .sheetButtons(
      cancel: SheetButton("Cancel", action: cancel),
      confirm: SheetButton("Save", disabled: !valid) {
        guard let w = v.weight ?? nil, let k = v.kcal ?? nil else { return }
        let p = DoseLabel(
          weightG: w, kcal: k, protein: (v.protein ?? nil) ?? 0, carbs: (v.carbs ?? nil) ?? 0, fat: (v.fat ?? nil) ?? 0,
          micros: parsed.micros
        ).per100
        // Per 100 g unrounded, worked out from the dose as typed (the table
        // stores per 100 g), so the card reads the dose back as typed.
        let input = SubstanceFoodInput(
          id: food?.id ?? UUID().uuidString.lowercased(), substance: "supplement", name: n, serving: p.serving, abv: nil,
          kcal100: p.kcal, kcalAuto: false, protein100: p.protein, carbs100: p.carbs, fat100: p.fat, micros: p.micros)
        let edited = [weight, kcal, fat, protein, carbs, label] != shownValues
        PastLogsSave.ask(if: edited && (try? session.read { try $0.editChangesPastLogs(input) }) == true, $pastLogs) { fixPast in
          // One save: a failure keeps the card open with its red line, nothing saved.
          do {
            try session.write {
              try $0.saveSupplement(input, fixPast: fixPast, switches: switches.changed, lists: listsToSave)
            }
            saved(.food(input.id))
          } catch {
            self.error = "Couldn't save on this phone: \(error)"
          }
        }
      })
    .pastLogsQuestion($pastLogs)
    .onChange(of: [weight, kcal, fat, protein, carbs]) {
      backs = ReadBack.kept(backs, texts: ["weight": weight, "kcal": kcal, "fat": fat, "protein": protein, "carbs": carbs])
    }
    .onChange(of: label) { savedLabel = savedLabel.kept(in: label) }
  }

  private func field(_ title: String, _ value: Binding<String>, placeholder: String = "–") -> some View {
    DecimalFieldRow(title: title, text: value, placeholder: placeholder, width: 110)
  }

  /// Moves each pasted energy, fat, protein or carbs line into its field
  /// (overwriting it, the value as pasted); every other line stays in the box.
  private func takeMacroLines(_ text: String) {
    let fields: [MacroKey: Binding<String>] = [.kcal: $kcal, .fat: $fat, .protein: $protein, .carbs: $carbs]
    let r = FoodTables.macroLines(text)
    for (key, back) in r.fields {
      fields[key]?.wrappedValue = back.text
      backs[key.rawValue] = back
    }
    if r.taken > 0 { label = r.rest.joined(separator: "\n") }
  }
}

private func within(_ v: Double??, _ lo: Double, _ hi: Double, required: Bool = false) -> Bool {
  guard let v else { return false }
  guard let x = v else { return !required }
  return x >= lo && x <= hi
}
