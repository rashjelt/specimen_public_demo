// A supplement's edit card (step 5b), the same on Substances and in
// Library: the item, which list it's on and how often, applied with
// Save. Split from SupplementViews.swift (2026-11-19) to keep files small.
import HealthCore
import HealthData
import SwiftUI

/// How often, as typed: daily, every other day, or every X days (with the
/// saved X behind it: shown rounded, kept in full while left alone).
enum Frequency: Equatable {
  case daily, eod
  case every(String, saved: ReadBack = ReadBack(nil))
  init(_ everyDays: Double?) {
    let saved = ReadBack(everyDays)
    self = everyDays == nil ? .daily : everyDays == 2 ? .eod : .every(saved.text, saved: saved)
  }
  /// nil = daily; .nan = not a valid number.
  var everyDays: Double? {
    switch self {
    case .daily: nil
    case .eod: 2
    case .every(let t, let saved): Routine.everyDays(typed: saved.saving(t)) ?? .nan
    }
  }
  var kind: Int {
    switch self {
    case .daily: 0
    case .eod: 1
    case .every: 2
    }
  }
}

/// A supplement's edit card, the same on Substances and in Library: the
/// item, then which list it's on and how often, applied with Save.
struct SupplementEditorView: View {
  let session: UserSession
  let product: IntakeProduct?
  let food: FoodItem?
  let routine: RoutineData
  let daily: Bool
  let today: String
  /// Show the list switch and How often (not when adding to a list being edited).
  var showLists = true
  /// After a save, with what was saved (a list editor adds it to its draft).
  var onSaved: ((ItemRef) -> Void)? = nil
  let done: () -> Void
  @State private var kind: String
  @State private var placement: Placement
  @State private var frequency: Frequency

  init(
    session: UserSession, kind: String, product: IntakeProduct?, food: FoodItem?, routine: RoutineData, daily: Bool, today: String,
    placement: Placement, showLists: Bool = true, onSaved: ((ItemRef) -> Void)? = nil, done: @escaping () -> Void
  ) {
    self.session = session
    self.product = kind == "product" ? product : nil
    self.food = kind == "food" ? food : nil
    self.routine = routine
    self.daily = daily
    self.today = today
    self.showLists = showLists
    self.onSaved = onSaved
    self.done = done
    let ref: ItemRef? = kind == "product" ? product.map { .product($0.id) } : food.map { .food($0.id) }
    _kind = State(initialValue: kind)
    _placement = State(initialValue: ref.map { Routine.placementOf(routine.items, $0) } ?? placement)
    _frequency = State(initialValue: Frequency(ref.flatMap { Routine.scheduleOf(routine.schedules, $0)?.everyDays }))
  }

  private var ref: ItemRef? { kind == "product" ? product.map { .product($0.id) } : food.map { .food($0.id) } }
  private var onList: Bool { [.am, .pm, .both].contains(placement) }

  var body: some View {
    let lists = Group {
      if showLists {
        Section {
          WebSegmented(
            selection: $placement, options: Routine.placements(daily: daily).map { ($0, Routine.placementLabel($0, daily: daily)) },
            inCard: true)
        } header: {
          CardHeader {
            Text("Which list it's on")
          }
        }
        if onList { frequencySection }
      }
    }
    if kind == "product" {
      SupplementForm(
        session: session, product: product, lists: lists, listsToSave: listsToSave,
        withCalories: product == nil ? { kind = "food" } : nil, cancel: done
      ) { saved($0) }
    } else {
      SupplementFoodForm(session: session, food: food, lists: lists, listsToSave: listsToSave, cancel: done) { saved($0) }
    }
  }

  /// Its list and How often, saved with the item (a changed How often
  /// counts from today); none when the card doesn't show them.
  private var listsToSave: SupplementLists? {
    showLists ? SupplementLists(placement: placement, everyDays: onList ? frequency.everyDays : nil, startDay: today) : nil
  }

  @ViewBuilder private var frequencySection: some View {
    let saved = ref.flatMap { Routine.scheduleOf(routine.schedules, $0)?.everyDays }
    let x = frequency.everyDays
    let next = ref.flatMap { Routine.nextDue(Routine.scheduleOf(routine.schedules, $0), from: today) }
    Section {
      WebSegmented(
        selection: Binding(
          get: { frequency.kind },
          set: { k in
            switch k {
            case 0: frequency = .daily
            case 1: frequency = .eod
            default: if case .every = frequency {} else { frequency = .every("3.5") }
            }
          }),
        options: [(0, "Daily"), (1, "Every other day"), (2, "Every X days")], inCard: true)
      if case .every(let t, let saved) = frequency {
        HStack {
          Text("Every")
          TextField("3.5", text: Binding(get: { t }, set: { frequency = .every($0, saved: saved.unchanged($0) ? saved : ReadBack(nil)) }))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 70)
            .textFieldStyle(.roundedBorder)
          Text("days")
        }
      }
    } header: {
      CardHeader {
        Text("How often")
      }
    } footer: {
      CardFooter {
        if let x, x.isNaN {
          Text("Type a number from \(Format.kg(Routine.minEveryDays)) to \(Format.kg(Routine.maxEveryDays)) (3.5 = twice a week).")
            .foregroundStyle(.red)
        } else if let x {
          if x == saved, let next {
            Text("Every \(Format.kg(x)) days. Next on the list: \(Format.dayLabel(next)).")
          } else {
            Text(
              "On the list today, then every \(Format.kg(x)) days\(x == 3.5 ? " (twice a week)" : x == 7 ? " (once a week)" : ""). Days off it count as not taken."
            )
          }
        } else {
          Text("On the list every day.")
        }
      }
    }
  }

  /// The form saved the item with its list and How often: only then.
  private func saved(_ r: ItemRef) {
    onSaved?(r)
    done()
  }
}

/// A supplement or medicine: a name and a strength per dose in mg, µg or
/// g. The strength counts as a micronutrient when the name is a nutrient;
/// pasted label lines count every one. A tap logs one dose.
struct SupplementForm<Lists: View>: View {
  let session: UserSession
  let product: IntakeProduct?
  let lists: Lists
  /// The editor's list and How often, saved with the item (nil: none).
  let listsToSave: SupplementLists?
  let withCalories: (() -> Void)?
  let cancel: () -> Void
  let saved: (ItemRef) -> Void
  @State private var name: String
  @State private var strength: String
  @State private var unit: String
  /// Several ingredients: the label box counts, not the strength
  /// (`SupplementContents`). Not saved: it starts from what the item has.
  @State private var several: Bool
  @State private var label: String
  @State private var error: String?
  @State private var pastLogs: PastLogsSave?
  @State private var switches: SupplementSwitchesDraft
  /// Strength and label as the form opened: an edit that leaves them (a
  /// new name) never asks about past logs.
  private let shownValues: [String]
  /// The saved label lines: shown rounded, each kept in full while shown.
  @State private var savedLabel: LabelReadBack

  init(
    session: UserSession, product: IntakeProduct?, lists: Lists, listsToSave: SupplementLists?, withCalories: (() -> Void)?,
    cancel: @escaping () -> Void, saved: @escaping (ItemRef) -> Void
  ) {
    self.session = session
    self.product = product
    self.lists = lists
    self.listsToSave = listsToSave
    self.withCalories = withCalories
    self.cancel = cancel
    self.saved = saved
    let labelled =
      product.map { SupplementContents.startsSeveral(name: $0.name, strength: $0.strength, unit: $0.strengthUnit, content: $0.content) }
      ?? false
    let savedLabel = LabelReadBack(labelled ? product!.content : [])
    _savedLabel = State(initialValue: savedLabel)
    let shown = [product?.strength.map(LoggedInput.strengthText) ?? "", product?.strengthUnit ?? "mg", savedLabel.text]
    _name = State(initialValue: product?.name ?? "")
    _strength = State(initialValue: shown[0])
    _unit = State(initialValue: shown[1])
    _several = State(initialValue: labelled)
    _label = State(initialValue: shown[2])
    _switches = State(
      initialValue: SupplementSwitchesDraft(
        hours: product?.affectsSleepHours, halfLife: product?.halfLifeHours, sleepEffect: product?.sleepEffect,
        inInsights: product?.inInsights ?? true, saved: product != nil))
    shownValues = shown
  }

  var body: some View {
    let s = supplementParsed(strength)
    let counting = SupplementContents.countingLabel(several: several, text: label)
    let parsed = supplementLabel(savedLabel.saving(counting))
    let fromLabel = !parsed.micros.isEmpty
    let n = name.trimmingCharacters(in: .whitespaces)
    let st = s ?? nil
    let content = Intake.supplementContent(name: n, strength: st, unit: st == nil ? nil : unit, label: parsed.micros)
    let tooPrecise = LoggedInput.strengthError(st)
    // Checked while hidden too: the strength is saved either way.
    let strengthOK = s != nil && (st.map { $0 >= 0 && $0 < 100_000 } ?? true) && tooPrecise == nil
    // Every X days not a number: Save waits (answer 5a), the red footer says why.
    let valid = !n.isEmpty && strengthOK && parsed.skipped.isEmpty && switches.error == nil && listsToSave?.ready != false
    let known = Intake.nutrientForName(n)
    CardList {
      Section {
        TextField("Name, e.g. Vitamin D", text: $name)
      }
      SupplementContentsCard(
        several: $several, strength: $strength, unit: $unit, label: $label, skipped: parsed.skipped, twice: parsed.twice,
        strengthError: tooPrecise, strengthUnsaved: !strengthOK,
        counts: Self.countsLine(content, fromLabel: fromLabel, nutrient: known?.name))
      if let withCalories {
        Section {
          Button("Has calories (fish oil, a gummy)? Add it with calories", action: withCalories).font(.sm)
        }
      }
      Section {
        SupplementSwitchesRows(
          draft: $switches, strength: SupplementContents.lateStrength(several: several, strength: st, unit: unit),
          late: product.map { (session, $0.name) })
      }
      lists
      if let error { Section { Text(error).foregroundStyle(.red) } }
    }
    .inlineTitle("\(product == nil ? "New" : "Edit") supplement or medicine")
    .navigationBarBackButtonHidden()
    .sheetButtons(
      cancel: SheetButton("Cancel", action: cancel),
      confirm: SheetButton("Save", disabled: !valid) {
        let input = IntakeProductInput(
          id: product?.id ?? UUID().uuidString.lowercased(), substance: "supplement", name: n, unit: Intake.doseUnit,
          defaultDose: 1, strength: st, strengthUnit: st == nil ? nil : unit, label: parsed.micros)
        let edited = [strength, unit, counting] != shownValues
        PastLogsSave.ask(if: edited && (try? session.read { try $0.editChangesPastLogs(input) }) == true, $pastLogs) { fixPast in
          // One save: a failure keeps the card open with its red line, nothing saved.
          do {
            try session.write {
              try $0.saveSupplement(input, fixPast: fixPast, switches: switches.changed, lists: listsToSave)
            }
            saved(.product(input.id))
          } catch {
            self.error = "Couldn't save on this phone: \(error)"
          }
        }
      })
    .pastLogsQuestion($pastLogs)
    .onChange(of: label) { savedLabel = savedLabel.kept(in: label) }
  }

  /// What a dose adds to Food's micronutrients, in plain words.
  static func countsLine(_ content: [Micro], fromLabel: Bool, nutrient: String?) -> String {
    if fromLabel {
      return
        "Each dose adds to your micronutrients: \(content.map { "\($0.name) \(Format.amount($0.amount)) \($0.unit)" }.joined(separator: ", "))."
    }
    if let m = content.first { return "Each dose adds \(Format.amount(m.amount)) \(m.unit) of \(m.name) to your micronutrients." }
    if let nutrient { return "Type the strength to count it as \(nutrient) in your micronutrients." }
    return "Not counted in your micronutrients (the name isn't a nutrient). Each tap logs one dose."
  }
}

/// Empty → .some(nil); a number → .some(x); anything else → nil.
func supplementParsed(_ s: String) -> Double?? {
  let t = s.trimmingCharacters(in: .whitespaces)
  if t.isEmpty { return .some(nil) }
  return Format.parseDecimal(t).map { .some($0) } ?? nil
}

/// Label lines without caffeine or nicotine;
/// `skipped` lines are left to fix before Save.
func supplementLabel(_ text: String) -> (micros: [Micro], skipped: [String], twice: [String]) {
  let p = Micros.parseMicroText(text)
  return (p.micros.filter { $0.key != "caffeine" && $0.key != "nicotine" }, p.skipped, p.twice)
}
