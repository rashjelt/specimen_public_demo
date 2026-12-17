// An ingredient's micronutrients (step 4a): moved out of
// IngredientFormView.swift (size), 2026-11-11.
import HealthCore
import HealthData
import SwiftUI

/// The paste box, and the lines a fill put there while Settings → Food,
/// "Review filled nutrients before adding" is on (Food plan step 2b): each
/// micronutrient line with the value it stands for, and the kcal and macro
/// lines, which the label reader reads back into the fields, and what the
/// last adding read and left.
struct PasteBox: Equatable {
  var text = ""
  var offered: [String: Micro] = [:]
  var offeredMacros: Set<String> = []
  /// The last adding's lines it couldn't read, those listed twice, and its
  /// "Read:" line.
  var skipped: [String] = []
  var twice: [String] = []
  var note: String?

  /// New lines offered (a fill's or a barcode's), by
  /// FoodTables.reviewOffer's rules; the user's own lines stay.
  func offering(_ lines: [String], micros: [String: Micro], macroLines: Set<String>) -> PasteBox {
    let previous = Set(offered.keys).union(offeredMacros)
    let r = FoodTables.reviewOffer(text, previous: previous, lines: lines)
    let shown = Set(r.text.components(separatedBy: "\n"))
    var box = self
    box.text = r.text
    box.offered = offered.filter { shown.contains($0.key) }.merging(micros.filter { r.added.contains($0.key) }) { _, new in new }
    box.offeredMacros = offeredMacros.filter(shown.contains).union(macroLines.filter(r.added.contains))
    return box
  }
}

/// Settings → Food's switches, kept on this phone (UserDefaults, like the
/// sparkle's): how this phone fills and shows a form, nothing the server or
/// an analysis uses. Step 3 (barcode) added the barcode review, off at
/// first, and the sources, on at first.
enum FoodSettings {
  static let reviewFill = "food.reviewFill"
  static let reviewBarcode = "food.reviewBarcode"
  static let showSources = "food.showSources"
  /// "7/7 ingredients" beside Micronutrients, on at first (2026-11-24).
  static let ingredientCount = "food.ingredientCount"
}

/// One of Settings → Food's switches on this phone.
struct FoodSettingSwitch: View {
  let id: String
  let title: String
  let help: String
  @AppStorage private var on: Bool

  init(key: String, on: Bool, id: String, title: String, help: String) {
    _on = AppStorage(wrappedValue: on, key)
    self.id = id
    self.title = title
    self.help = help
  }

  var body: some View {
    Toggle(isOn: $on) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(help).font(.xs).foregroundStyle(.secondary)
      }
    }
    .accessibilityIdentifier(id)
  }
}

/// Micronutrients per 100: the list (by class) with each value's source,
/// the food tables' fill and Check: line (Food plan step 2a), a profile's
/// estimates in their own group (2b), one to add, a label to paste.
struct MicrosEditor: View {
  let unit: String
  @Binding var micros: [Micro]
  @Binding var paste: PasteBox
  /// "Check: Iodine Fineli 20 µg, Matvaretabellen 0.7 µg" under the list.
  let check: String?
  /// The latest pick's "Differs from the label" line, under the fill button.
  let warning: String?
  let onFill: () -> Void
  /// "Add pasted lines": the form puts the macros and "of which" values in
  /// their fields and the list in `micros`.
  let onPasted: (PastedLines) -> Void

  @AppStorage(FoodSettings.showSources) private var showSources = true
  /// The one-nutrient row and the paste box: open only when its button is
  /// tapped, or when a review fill put lines in the box (2026-11-19).
  @State private var manualOpen = false
  @State private var oneName = ""
  @State private var oneAmount = ""
  @State private var oneUnit = "mg"
  @State private var unitPicked = false

  /// Name suggestions: nicotine lives on Substances, salt is typed as sodium.
  private static let suggestions = Micros.defs.filter { !Micros.isOfWhich($0.key) && $0.key != "nicotine" && $0.key != "salt" }

  var body: some View {
    // The list shows whenever there are values; the database fill and the
    // manual entry stay below it (the user's layout, 2026-11-19).
    if !micros.isEmpty {
      // Grey, as the class rows under it; the nutrients themselves stay black (your pick, 2026-11-26).
      Text("Micronutrients per 100 \(unit)").font(.base).foregroundStyle(.secondary).formRow(top: 12)
      let estimated = micros.filter { FoodTables.isEstimate($0.source) }
      let listed = micros.filter { !FoodTables.isEstimate($0.source) }
      if !listed.isEmpty {
        MicroGroupsList(micros: listed, key: \.key, name: \.name) { row($0) }
      }
      // A profile's literature estimates: their own group at the end, never
      // mixed in with the tables' values.
      if !estimated.isEmpty {
        Text("Estimates from studies".uppercased()).font(.xs.weight(.medium)).tracking(0.3).foregroundStyle(.secondary)
          .rowPadding(top: 7, bottom: 7)
        ForEach(estimated, id: \.key) { row($0) }
      }
      if let check { Text(check).font(.sm).foregroundStyle(.orange).formRow() }
    }
    fillButton
    manualButton
    if manualOpen { manualEntry }
  }

  /// Opens and closes the manual entry; the same words with or without a list (your pick, 2026-11-26).
  private var manualButton: some View {
    Button {
      Motion.toggle($manualOpen)
    } label: {
      // Centred as the database button above it; the chevron keeps the right edge.
      Text("Paste a label (optional)")
        .font(.sm.weight(.medium))
        .frame(maxWidth: .infinity, minHeight: 20)
        .overlay(alignment: .trailing) { Chevron(open: manualOpen) }
      .padding(.vertical, 8)
      .padding(.horizontal, 12)
      .chipBackground(radius: 12)
      .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .formRow()
    // A review fill's lines wait in the box: shown, or the fill looks like it did nothing.
    .onChange(of: paste.offered.count + paste.offeredMacros.count) { old, new in
      if new > old { manualOpen = true }
    }
  }

  /// One nutrient at a time, and the paste box.
  @ViewBuilder private var manualEntry: some View {
    HStack(spacing: 6) {
      TextField("Nutrient", text: $oneName)
        .font(.sm)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .chipBackground(radius: 10)
        .onChange(of: oneName) { _, n in
          // A known nutrient switches the unit to its own (Vitamin D → µg).
          if !unitPicked { oneUnit = Micros.findDef(n)?.unit ?? "mg" }
        }
      TextField("Amount", text: $oneAmount)
        .font(.sm)
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.center)
        .padding(.vertical, 8)
        .frame(width: 72)
        .chipBackground(radius: 10)
      Picker("Unit", selection: Binding(get: { oneUnit }, set: { oneUnit = $0; unitPicked = true })) {
        ForEach(["mg", "µg", "g"], id: \.self) { Text($0).tag($0) }
      }
      .labelsHidden()
      .pickerStyle(.menu)
      .fixedSize()
      Button("Add", action: addOne).buttonStyle(.chipAccent).disabled(oneMicro == nil)
    }
    .formRow()
    let needle = oneName.trimmingCharacters(in: .whitespaces).lowercased()
    if !needle.isEmpty, Micros.findDef(oneName) == nil {
      ForEach(Self.suggestions.filter { $0.name.lowercased().hasPrefix(needle) }.prefix(4), id: \.key) { d in
        Button(d.name) { oneName = d.name }.font(.sm).buttonStyle(.borderless).formRow()
      }
    }
    ZStack(alignment: .topLeading) {
      if paste.text.isEmpty {
        Text(
          "You can paste any nutrients here, one nutrient per line. The app alerts if something is off.\n\nFor example:\nEnergy 362 kcal\nVitamin C 12 mg"
        )
        .font(.xs)
        .foregroundStyle(.tertiary)
        .padding(.top, 8)
        .padding(.leading, 5)
      }
      TextEditor(text: $paste.text).font(.sm).frame(minHeight: 140).scrollContentBackground(.hidden)
    }
    .padding(.horizontal, 4)
    .chipBackground(radius: 12)
    .formRow()
    VStack(alignment: .leading, spacing: 4) {
      Button {
        addPasted()
      } label: {
        Text("Add pasted lines").font(.sm.weight(.medium)).frame(maxWidth: .infinity, minHeight: 20).padding(.vertical, 8)
          .chipBackground(radius: 12)
      }
      .buttonStyle(.borderless)
      .disabled(paste.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      if let note = paste.note { Text(note).font(.xs).foregroundStyle(.secondary) }
      let twice = paste.twice
      let unread = paste.skipped.count - twice.count
      if unread > 0 {
        Text("Couldn't read \(unread) line\(unread > 1 ? "s" : "") — left in the box to fix.")
          .font(.xs)
          .foregroundStyle(.red)
      }
      if !twice.isEmpty {
        Text("Listed twice: \(twice.joined(separator: ", ")) — left in the box to fix.")
          .font(.xs)
          .foregroundStyle(.red)
      }
    }
    .formRow()
  }

  /// "Iron 4.1 mg, Fineli": where the value came from, grey.
  private func row(_ m: Micro) -> some View {
    HStack {
      Text(m.name)
      Spacer()
      HStack(spacing: 0) {
        Text("\(Format.kg(m.amount)) \(m.unit)").monospacedDigit()
        if showSources, let source = FoodTables.sourceLabel(m.source) { Text(", \(source)").foregroundStyle(.secondary) }
      }
      Button {
        micros.removeAll { $0.key == m.key }
      } label: {
        Image(systemName: "xmark").font(.xs).frame(width: 24, height: 24).contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .foregroundStyle(.secondary)
      .accessibilityLabel("Remove \(m.name)")
    }
    .font(.sm)
    .formRow()
  }

  /// The second way to fill the list: from the bundled food tables.
  @ViewBuilder private var fillButton: some View {
    Button {
      onFill()
    } label: {
      Text("Add missing micronutrients from a database")
        .font(.sm.weight(.medium))
        .frame(maxWidth: .infinity, minHeight: 20)
        .padding(.vertical, 8)
        .chipBackground(radius: 12)
    }
    .buttonStyle(.borderless)
    // The card's first row when there is no list yet: the card's top padding.
    .formRow(top: micros.isEmpty ? 12 : 2)
    if let warning { Text(warning).font(.sm).foregroundStyle(.orange).formRow() }
  }

  private var oneMicro: Micro? {
    guard let amount = Format.parseDecimal(oneAmount) else { return nil }
    return Micros.make(oneName, amount, oneUnit).map { entered($0) }
  }

  /// Typed or pasted here: shown as "entered", never replaced by a table.
  private func entered(_ m: Micro) -> Micro {
    var m = m
    m.source = FoodTables.entered
    return m
  }

  private func addOne() {
    guard let m = oneMicro else { return }
    // Replaces an existing value for the same nutrient instead of summing.
    micros = Micros.merge(micros.filter { Micros.sameNutrient($0) != Micros.sameNutrient(m) } + [m])
    oneName = ""
    oneAmount = ""
    oneUnit = "mg"
    unitPicked = false
  }

  /// A line a fill offered and left as it was keeps its value and source;
  /// the rest is read as a label (the source taken off first), "entered"
  /// (FoodTables.addPasted). The lines it couldn't read stay to fix.
  private func addPasted() {
    let r = FoodTables.addPasted(paste.text, offered: paste.offered, current: micros)
    onPasted(r)
    paste = PasteBox(text: r.skipped.joined(separator: "\n"), skipped: r.skipped, twice: r.twice, note: Self.readSummary(r.macros, r.read))
  }

  /// The label's order, as the fields above (2026-11-13).
  private static let macroWords: [(MacroKey, String)] = [
    (.kcal, "kcal"), (.fat, "fat"), (.carbs, "carbs"), (.fiber, "fibre"), (.protein, "protein"),
  ]

  /// "Read: kcal, fat, protein, saturated, sugars, 12 micronutrients.";
  /// a barcode's fetch says "From Open Food Facts: …" (2026-11-16).
  static func readSummary(_ macros: [MacroKey: Double], _ micros: [Micro], lead: String = "Read") -> String? {
    let main = macroWords.filter { macros[$0.0] != nil }.map(\.1)
    let ofWhich = Micros.ofWhichKeys.filter { k in micros.contains { $0.key == k } }.map {
      (Micros.ofWhichLabels[$0] ?? $0).lowercased()
    }
    let rest = micros.filter { !Micros.isOfWhich($0.key) }.count
    let parts = [main.joined(separator: ", "), ofWhich.joined(separator: ", "), rest > 0 ? "\(rest) micronutrient\(rest > 1 ? "s" : "")" : ""]
      .filter { !$0.isEmpty }
    return parts.isEmpty ? nil : "\(lead): \(parts.joined(separator: ", "))."
  }
}

/// A micronutrient list under class headings,
/// closed until tapped (remembered on this phone, the same for every list);
/// one class alone needs no heading. The ingredient form's (moved from
/// FoodView.swift when Food's Micronutrients got its own screen, 2026-11-24).
struct MicroGroupsList<T, Row: View>: View {
  let micros: [T]
  let key: (T) -> String
  let name: (T) -> String
  @ViewBuilder let row: (T) -> Row
  /// The open classes on screen, saved for the next list. Plain state, not
  /// @AppStorage: a stored value's change redraws outside the animation, so
  /// a class opened without one (your find, 2026-11-12).
  @State private var opened: [String]
  private static var storeKey: String { "micro-groups-open" }

  init(micros: [T], key: @escaping (T) -> String, name: @escaping (T) -> String, @ViewBuilder row: @escaping (T) -> Row) {
    self.micros = micros
    self.key = key
    self.name = name
    self.row = row
    let saved = UserDefaults.standard.string(forKey: Self.storeKey) ?? "[]"
    _opened = State(initialValue: (try? JSONDecoder().decode([String].self, from: Data(saved.utf8))) ?? [])
  }

  var body: some View {
    let groups = Micros.grouped(micros, key: key, name: name)
    if groups.count == 1 {
      ForEach(Array(groups[0].items.enumerated()), id: \.offset) { row($0.element) }
    } else {
      ForEach(groups, id: \.group) { g in
        let isOpen = opened.contains(g.group.rawValue)
        Button {
          toggle(g.group.rawValue)
        } label: {
          HStack {
            Text(g.group.label.uppercased()).font(.xs.weight(.medium)).tracking(0.3).foregroundStyle(.secondary)
            Spacer()
            Chevron(open: isOpen)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowPadding(top: 7, bottom: 7)
        if isOpen {
          ForEach(Array(g.items.enumerated()), id: \.offset) { row($0.element) }
        }
      }
    }
  }

  private func toggle(_ g: String) {
    let next = opened.contains(g) ? opened.filter { $0 != g } : opened + [g]
    withAnimation(Motion.openClose(opening: !opened.contains(g))) { opened = next }
    UserDefaults.standard.set(String(decoding: (try? JSONEncoder().encode(next)) ?? Data("[]".utf8), as: UTF8.self), forKey: Self.storeKey)
  }
}
