// Settings → Substances: what the tab shows, the caffeine-free night and
// the caffeine half-life, where alcohol is logged, one Daily supplement list
// or AM and PM. One group since 2026-11-11 (moved from SettingsView.swift).
import HealthCore
import HealthData
import SwiftUI

struct SubstanceSections: View {
  let settings: SubstanceSettings
  let actions: SettingsActions
  @State private var s: SubstanceSettings
  @State private var notice: Notice?
  @State private var confirmDaily = false

  init(settings: SubstanceSettings, actions: SettingsActions) {
    self.settings = settings
    self.actions = actions
    _s = State(initialValue: settings)
  }

  private func showSwitch(_ path: WritableKeyPath<SubstanceSettings, Bool>, id: String, title: String, help: String) -> some View {
    // Show Caffeine adds and removes two rows: on the List's own animation (DESIGN.md, Motion).
    switchRow(
      Binding(get: { s[keyPath: path] }, set: { toggle(path, $0) }).animation(Motion.change), id: id, title: title, help: help)
  }

  /// A switch with its grey line under the title.
  private func switchRow(_ isOn: Binding<Bool>, id: String, title: String, help: String) -> some View {
    Toggle(isOn: isOn) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(help).font(.xs).foregroundStyle(.secondary)
      }
    }
    .accessibilityIdentifier(id)
  }

  /// One part per substance under a grey title (the user's request, 2026-11-16).
  var body: some View {
    SettingsCard {
      SettingsSubheading("Caffeine")
      showSwitch(\.caffeine, id: "settings.caffeine", title: "Show Caffeine", help: "Coffee, energy drinks and caffeine tablets.")
      if s.caffeine {
        caffeineFreeRow
        HalfLifeRow(settings: s, actions: actions)
      }
      SettingsSubheading("Nicotine")
      showSwitch(\.nicotine, id: "settings.nicotine", title: "Show Nicotine", help: "Pouches, cigarettes and vapes.")
      SettingsSubheading("Alcohol")
      // A switch like Caffeine's and Nicotine's (the user's choice and
      // line, 2026-11-19; was "Log alcohol in Food or Substances"). Off,
      // a drink is logged in Food like any food, or with Night out.
      switchRow(
        Binding(get: { s.alcoholOnSubstances }, set: setAlcohol), id: "settings.alcohol", title: "Show Alcohol",
        help: "Turn this on if you drink alcohol outside nights out. If only during nights out, turn it off and log drinks with Night out.")
      showSwitch(\.nightOut, id: "settings.nightOut", title: "Show Night out", help: "Start a night out, drinks and recent nights.")
      SettingsSubheading("Supplements")
      showSwitch(
        \.supplements, id: "settings.supplements", title: "Show Supplements", help: "Your lists, the schedule, Today's card and Insights.")
      ChoiceRow(
        title: "Supplement lists", help: nil, id: "settings.daily",
        selection: Binding(get: { s.dailyList }, set: setDaily), options: [(false, "AM and PM"), (true, "One Daily list")])
    } note: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Hidden ones come back when switched on. Past logs stay saved.")
        if let notice { Text(notice.text).foregroundStyle(notice.failed ? Color.red : Color.secondary) }
      }
    }
    .onChange(of: settings) { _, new in s = new }
    .alert("Change to one Daily list?", isPresented: $confirmDaily) {
      Button("Cancel", role: .cancel) {}
      Button("Change to one Daily list") { applyDaily(true) }
    } message: {
      Text(
        "Your AM and PM supplements will be combined into one list. What you've already logged stays logged as AM or PM.\n\nIf you change back to AM and PM later, everything will be on AM and you'll need to move items to PM again."
      )
    }
  }

  /// Caffeine-free night (batch D, reworded 2026-11-11): the level's limits
  /// at sleep onset, used by Insights → Substances and sleep and Substances'
  /// "mostly cleared". Segments since 2026-11-11 (the menu felt laggy).
  private var caffeineFreeRow: some View {
    let l = s.caffeineFreeLevel
    let (big, medium) = (CaffeineBigDose.large, CaffeineBigDose.medium)
    return ChoiceRow(
      title: "What counts as a caffeine-free night?",
      help:
        "Estimates based on the caffeine still in your body when you fall asleep. Under \(Format.metric(l.freeMg)) mg: caffeine-free. \(Format.metric(l.nightMg)) mg or more: a caffeine night; in between counts as neither. A big dose close to sleep (at least \(Format.kg(big.mg)) mg within \(Format.kg(big.withinH)) h, or \(Format.kg(medium.mg)) mg within \(Format.kg(medium.withinH)) h) is a caffeine night at every level. Also sets when Substances says caffeine is mostly cleared.",
      id: "settings.caffeineFree",
      selection: Binding(get: { s.caffeineFreeLevel }, set: setLevel),
      options: CaffeineLevel.allCases.map { ($0, $0.label) })
  }

  private func setLevel(_ level: CaffeineLevel) {
    guard level != s.caffeineFreeLevel else { return }
    let before = s.caffeineFreeLevel
    s.caffeineFreeLevel = level
    notice = nil
    do {
      try actions.write { try $0.saveCaffeineFreeLevel(level) }
    } catch {
      s.caffeineFreeLevel = before
      notice = Notice(text: settingsFailure(error), failed: true)
    }
  }

  private func toggle(_ path: WritableKeyPath<SubstanceSettings, Bool>, _ on: Bool) {
    let before = s
    s[keyPath: path] = on
    notice = nil
    let next = s
    do {
      try actions.write {
        try $0.saveSubstanceSwitches(
          caffeine: next.caffeine, nicotine: next.nicotine, nightOut: next.nightOut, supplements: next.supplements)
      }
    } catch {
      s = before
      notice = Notice(text: settingsFailure(error), failed: true)
    }
  }

  private func setAlcohol(_ onSubstances: Bool) {
    guard onSubstances != s.alcoholOnSubstances else { return }
    let before = s
    s.alcoholOnSubstances = onSubstances
    notice = nil
    do {
      try actions.write { try $0.saveAlcoholOnSubstances(onSubstances) }
    } catch {
      s = before
      notice = Notice(text: settingsFailure(error), failed: true)
    }
  }

  /// Daily asks first (the AM and PM lists are combined); back to AM and PM doesn't.
  private func setDaily(_ daily: Bool) {
    guard daily != s.dailyList else { return }
    if daily {
      confirmDaily = true
    } else {
      applyDaily(false)
    }
  }

  private func applyDaily(_ daily: Bool) {
    let before = s
    s.dailyList = daily
    notice = nil
    do {
      try actions.write { try $0.saveSupplementDaily(daily) }
      notice = Notice(
        text: daily
          ? "One Daily list. Past logs stay as AM or PM; it shows on Today all day until everything is taken."
          : "Everything is on AM now: move items to PM from each one's edit card. Past Daily logs stay as Daily.")
    } catch {
      s = before
      notice = Notice(text: settingsFailure(error), failed: true)
    }
  }
}

/// A two-way choice in a row: its title, the choices across the row, a grey
/// line under them.
struct ChoiceRow<Value: Hashable>: View {
  let title: String?
  let help: String?
  let id: String
  @Binding var selection: Value
  let options: [(value: Value, label: String)]

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let title { Text(title) }
      WebSegmented(selection: $selection, options: options, inCard: true)
        .accessibilityIdentifier(id)
      if let help { Text(help).font(.xs).foregroundStyle(.secondary) }
    }
    .padding(.vertical, 2)
  }
}

/// Caffeine half-life (2026-11-11): from your nights (the average 4 h until
/// they show one), always the 4 h average, or your own number. Your number
/// is saved as typed, 800 ms after the last keystroke when it's 1–24 h.
private struct HalfLifeRow: View {
  let settings: SubstanceSettings
  let actions: SettingsActions
  @State private var source: HalfLifeSource
  @State private var own: String
  @State private var error: String?
  @State private var timer: Task<Void, Never>?

  private static let saveAfter: Duration = .milliseconds(800)

  init(settings: SubstanceSettings, actions: SettingsActions) {
    self.settings = settings
    self.actions = actions
    _source = State(initialValue: settings.halfLifeSource)
    _own = State(initialValue: Self.text(settings.ownHalfLifeH))
  }

  /// 5.25 → "5,25", 6 → "6" (as Profile's height).
  static func text(_ h: Double?) -> String {
    guard let h else { return "" }
    let t = h == h.rounded(.towardZero) ? String(Int(h)) : String(h)
    return t.replacingOccurrences(of: ".", with: ",")
  }

  /// Short enough for three segments across the card.
  private static func label(_ s: HalfLifeSource) -> String {
    switch s {
    case .nights: "Your nights"
    case .average: "4 h"
    case .own: "Your own"
    }
  }

  private var help: String {
    let h = settings.fittedHalfLifeH
    let what: String
    switch source {
    case .nights:
      what = h.map { "Your nights estimate \(Format.kg($0)) h (Insights → Substances and sleep)." }
        ?? "4 h (the average) until your nights show your own estimated half-life in Insights → Substances and sleep."
    case .average: what = "The average adult's 4 h; your nights aren't used."
    case .own: what = "Your own number, 1–24 h."
    }
    return what + " Used for the caffeine still in your body at sleep onset and for when it's mostly cleared."
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Caffeine half-life")
      WebSegmented(
        selection: Binding(get: { source }, set: pick), options: HalfLifeSource.allCases.map { ($0, Self.label($0)) }, inCard: true
      )
      .accessibilityIdentifier("settings.halfLife")
      if source == .own {
        LabeledContent("Your half-life") {
          HStack(spacing: 4) {
            TextField("4", text: $own)
              .keyboardType(.decimalPad)
              .multilineTextAlignment(.trailing)
              .frame(width: 80)
              .accessibilityIdentifier("settings.halfLife.own")
            Text("h").foregroundStyle(.secondary)
          }
        }
      }
      Text(help).font(.xs).foregroundStyle(.secondary)
      if let error { Text(error).font(.xs).foregroundStyle(.red) }
    }
    .padding(.vertical, 2)
    .onChange(of: own) { _, _ in saveOwnLater() }
    .onChange(of: settings) { old, new in
      if old.halfLifeSource != new.halfLifeSource { source = new.halfLifeSource }
      if old.ownHalfLifeH != new.ownHalfLifeH, Format.parseDecimal(own) != new.ownHalfLifeH { own = Self.text(new.ownHalfLifeH) }
    }
  }

  /// Your own number waits for one to be typed; the others save at once.
  private func pick(_ next: HalfLifeSource) {
    guard next != source else { return }
    source = next
    error = nil
    timer?.cancel()
    if next == .own {
      if !own.isEmpty { saveOwnLater(at: .zero) }
      return
    }
    // Your saved number goes along, so a quick switch back can't lose it.
    save(next, settings.ownHalfLifeH)
  }

  private func saveOwnLater(at delay: Duration = saveAfter) {
    guard source == .own else { return }
    timer?.cancel()
    error = nil
    timer = Task {
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      let typed = own.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !typed.isEmpty else { return }
      guard let h = Format.parseDecimal(typed) else {
        error = "Half-life must be 1–24 h"
        return
      }
      save(.own, h)
    }
  }

  private func save(_ next: HalfLifeSource, _ h: Double?) {
    do {
      try actions.write { try $0.saveCaffeineHalfLife(next, ownH: h) }
    } catch {
      self.error = settingsFailure(error)
    }
  }
}
