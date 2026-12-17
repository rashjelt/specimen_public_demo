// Substances → Library (step 5a): Drinks,
// Caffeine and Nicotine, each closed until tapped with its + buttons; tap
// an item to edit it, Delete on each, Restore under Deleted (gone for good
// 90 days after). Search looks through every group. Supplements (step 5b)
// open the same edit card as on Substances, with their list and how often.
// The edit cards are in SubstanceForms.swift.
import HealthCore
import HealthData
import SwiftUI

/// What the Library edits.
enum SubstanceEdit: Identifiable {
  case food(substance: String, FoodItem?)
  case product(substance: String, IntakeProduct?)
  case supplement(kind: String, id: String?)
  var id: String {
    switch self {
    case .supplement(let k, let i): "supplement:\(k):\(i ?? "new")"
    case .food(let s, let f): "food:\(s):\(f?.id ?? "new")"
    case .product(let s, let p): "product:\(s):\(p?.id ?? "new")"
    }
  }
}

struct SubstanceLibraryView: View {
  @Environment(\.accent) private var accent
  let session: UserSession
  @State private var library: SubstanceLibrary?
  @State private var unreadable = false
  @State private var q = ""
  @State private var open: Set<String> = []
  @State private var editing: SubstanceEdit?
  @State private var removing: Entry?
  @State private var error: String?

  /// Deleted items leave for good after this many days.
  static let keepDeletedDays = 90
  static let groups = ["Drinks", "Caffeine", "Nicotine", sleepGroup, "Supplements"]
  /// Supplements with Affects sleep on, apart from the rest.
  static let sleepGroup = "Affects sleep"

  struct Entry: Identifiable, Equatable {
    let group: String
    let kind: String  // "food" or "product"
    let itemId: String
    let name: String
    let detail: String
    let archived: Bool
    let edit: SubstanceEdit
    var id: String { "\(kind):\(itemId)" }
    static func == (a: Entry, b: Entry) -> Bool { a.id == b.id && a.detail == b.detail && a.archived == b.archived }
  }

  var body: some View {
    Group {
      if let library { list(library) } else if unreadable { CardList { Section { UnreadableLine() } } } else { ProgressView() }
    }
    .navigationTitle("Library")
    .task {
      let failed = await ReadoutFeed.run(session.readouts.substanceLibrary(), name: "substanceLibrary", hadValue: library != nil) {
        library = $0
      }
      if failed { unreadable = true }
    }
    .sheet(item: $editing) { e in
      NavigationStack {
        switch e {
        case .food(let s, let f): SubstanceFoodForm(session: session, food: f, substance: s) { editing = nil }
        case .product(let s, let p): IntakeProductForm(session: session, product: p, substance: s) { editing = nil }
        case .supplement(let k, let i):
          if let library {
            SupplementEditorView(
              session: session, kind: k, product: i.flatMap { i in library.products.first { $0.id == i } },
              food: i.flatMap { i in library.foods.first { $0.id == i } }, routine: library.routine,
              daily: library.settings.dailyList, today: FoodDay.foodDayKey(Date()), placement: .asNeeded
            ) { editing = nil }
          }
        }
      }
    }
    .confirmationDialog(
      removing.map { "Delete \($0.name)?" } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      titleVisibility: .visible, presenting: removing
    ) { e in
      Button("Delete", role: .destructive) { write { try $0.deleteSubstance(kind: e.kind, id: e.itemId) } }
    } message: { _ in
      Text(
        "It moves to Deleted at the bottom of the library: restore it there within 90 days, then it's gone for good. Past logs stay saved."
      )
    }
  }

  private func entries(_ l: SubstanceLibrary) -> [Entry] {
    let foods = l.foods.filter { $0.substance == "alcohol" || $0.substance == "caffeine" }.map { f in
      Entry(
        group: f.substance == "alcohol" ? "Drinks" : "Caffeine", kind: "food", itemId: f.id, name: f.name,
        detail: Self.foodDetail(f), archived: f.archived, edit: .food(substance: f.substance!, f))
    }
    let products = l.products.filter { $0.substance == "caffeine" || $0.substance == "nicotine" }.map { p in
      Entry(
        group: p.substance == "caffeine" ? "Caffeine" : "Nicotine", kind: "product", itemId: p.id, name: p.name,
        detail: p.substance == "caffeine"
          ? (p.unit == Intake.mgUnit ? "calorie-free, you type the mg" : "calorie-free, \(p.detail)") : p.detail,
        archived: p.archived, edit: .product(substance: p.substance, p))
    }
    let daily = l.settings.dailyList
    let onList = { (r: ItemRef) in "\(Routine.placementLabel(Routine.placementOf(l.routine.items, r), daily: daily)), " }
    let supplements =
      l.products.filter { $0.substance == "supplement" }.map { p in
        Entry(
          group: p.affectsSleepHours == nil ? "Supplements" : Self.sleepGroup, kind: "product", itemId: p.id, name: p.name,
          detail: onList(.product(p.id)) + Supplement(product: p).libraryDetail, archived: p.archived,
          edit: .supplement(kind: "product", id: p.id))
      }
      + l.foods.filter { $0.substance == "supplement" }.map { f in
        Entry(
          group: f.affectsSleepHours == nil ? "Supplements" : Self.sleepGroup, kind: "food", itemId: f.id, name: f.name,
          detail: onList(.food(f.id)) + Supplement(food: f).libraryDetail, archived: f.archived,
          edit: .supplement(kind: "food", id: f.id))
      }
    return (foods + products + supplements).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
  }

  private func shown(_ group: String, _ s: SubstanceSettings) -> Bool {
    switch group {
    case "Drinks": s.nightOut
    case "Caffeine": s.caffeine
    case "Nicotine": s.nicotine
    case "Supplements", Self.sleepGroup: s.supplements
    default: true
    }
  }

  private func adds(_ group: String) -> [(String, SubstanceEdit)] {
    switch group {
    case "Drinks": [("+ Drink", .food(substance: "alcohol", nil))]
    case "Caffeine": [("+ Calorie-free", .product(substance: "caffeine", nil)), ("+ With calories", .food(substance: "caffeine", nil))]
    case "Supplements": [("+ Supplement", .supplement(kind: "product", id: nil)), ("+ With calories", .supplement(kind: "food", id: nil))]
    // An item gets here by its Affects sleep switch, so nothing is added here.
    case Self.sleepGroup: []
    default: [("+ Nicotine", .product(substance: "nicotine", nil))]
    }
  }

  private func goneOn(_ id: String, _ l: SubstanceLibrary) -> String {
    let day = l.deletedAt[id].flatMap { Timestamp.parse($0) }.map { FoodDay.foodDayKey($0) } ?? FoodDay.foodDayKey(Date())
    return "gone for good \(Format.dayLabel(FoodDay.addDays(day, Self.keepDeletedDays)))"
  }

  @ViewBuilder private func list(_ l: SubstanceLibrary) -> some View {
    let all = entries(l)
    let needle = q.trimmingCharacters(in: .whitespaces).lowercased()
    let deleted = all.filter(\.archived)
    CardList {
      if let error { Section { Text(error).foregroundStyle(.red) } }
      if !needle.isEmpty {
        let hits = all.filter { $0.name.lowercased().contains(needle) || $0.group.lowercased().contains(needle) }
        Section {
          if hits.isEmpty { Text("Nothing found.").foregroundStyle(.secondary) }
          ForEach(hits) { e in row(e, sub: "\(e.group)\(e.archived ? ", deleted" : ""), \(e.detail)") }
        }
      } else {
        ForEach(Self.groups.filter { shown($0, l.settings) }, id: \.self) { g in
          let xs = all.filter { $0.group == g && !$0.archived }
          // With nothing switched on the group would open to nothing.
          if !(g == Self.sleepGroup && xs.isEmpty) {
            group(g, count: xs.count) {
              ForEach(xs) { e in row(e, sub: e.detail) }
              if !adds(g).isEmpty {
                HStack(spacing: 20) {
                  ForEach(adds(g), id: \.0) { a in
                    Button(a.0) { editing = a.1 }.buttonStyle(.borderless).font(.sm.weight(.medium)).foregroundStyle(accent)
                  }
                }
              }
            }
          }
        }
        if !deleted.isEmpty {
          group("Deleted", count: deleted.count) {
            ForEach(deleted) { e in row(e, sub: "\(e.group), \(goneOn(e.itemId, l))") }
          }
        }
      }
      Section {
        Text(
          "Anything with calories is a food: its calories count and its caffeine and nutrients come from the label. Calorie-free items count caffeine, nicotine or a supplement's nutrients. Editing a label updates what you logged; amounts never change. Supplements include medicines. Deleted items leave for good after 90 days; past logs stay saved."
        )
        .font(.xs)
        .foregroundStyle(.secondary)
        .listRowBackground(Color.clear)
      }
    }
    .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
  }

  @ViewBuilder private func group<C: View>(_ title: String, count: Int, @ViewBuilder content: () -> C) -> some View {
    let isOpen = open.contains(title)
    Section {
      Button {
        withAnimation(Motion.openClose(opening: !isOpen)) { if isOpen { open.remove(title) } else { open.insert(title) } }
      } label: {
        HStack {
          Text(title).fontWeight(.medium)
          Spacer()
          Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
          Chevron(open: isOpen)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if isOpen { content() }
    }
  }

  private func row(_ e: Entry, sub: String) -> some View {
    HStack {
      Button {
        if !e.archived { editing = e.edit }
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(e.name).fontWeight(.medium).lineLimit(1)
          Text(sub).font(.sm).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(e.archived)
      .opacity(e.archived ? 0.5 : 1)
      if e.archived {
        Button("Restore") { write { try $0.restoreSubstance(kind: e.kind, id: e.itemId) } }
          .buttonStyle(.borderless)
          .font(.sm.weight(.medium))
      } else {
        Button("Delete") { removing = e }
          .buttonStyle(.borderless)
          .font(.sm.weight(.medium))
          .foregroundStyle(.red)
      }
    }
  }

  private func write(_ change: (LocalDatabase) throws -> Void) {
    do {
      try session.write(change)
      error = nil
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
    }
  }

  /// "330 ml, 4.7 %, 210 kcal, 1.0 std".
  static func foodDetail(_ f: FoodItem) -> String {
    let ml = f.serving ?? f.defaultGrams ?? 100
    let caffeine = Micros.amount(f.micros, "caffeine")
    let g = f.abv.map { $0 > 0 ? Alcohol.grams(ml: ml, abv: $0) : 0 } ?? 0
    return [
      "\(Format.metric(ml)) ml",
      f.abv.map { "\(Format.kg($0)) %" },
      "\(Format.metric(f.per100.kcal * ml / 100)) kcal",
      g > 0 ? "\(Format.num(Alcohol.standardDrinks(g), 1)) std" : nil,
      caffeine.flatMap { $0 != 0 ? "\(Format.metric($0 * ml / 100)) mg caffeine" : nil },
    ].compactMap { $0 }.joined(separator: ", ")
  }
}
