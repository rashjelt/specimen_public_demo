// Supplements on Substances (step 5b): the AM and PM lists (or one
// Daily list) with round checkmarks, swipe left to skip today, As needed
// as one-tap tiles with today's doses counted, the list editors, a supplement's edit
// card with its list and how often. The coming days' schedule:
// SupplementScheduleView.swift; the sheet: SupplementFlow.swift.
import HealthCore
import HealthData
import SwiftUI

/// Where a supplement sheet goes.
enum SupplementRoute: Hashable {
  /// The Night Out screen's Supplements sheet: the lists themselves.
  case lists
  /// Edit mode's "+ Add to AM" ("am", "pm" or "asNeeded"): from the
  /// library or a new one (2026-11-19; the list editors were before).
  case addTo(String)
  /// A supplement's edit card: kind "product" or "food", nil id = new.
  case edit(kind: String, id: String?, placement: Placement)
}

/// The round checkmark (Apple Reminders style). The circle is 28 pt; the
/// button around it takes a 44 pt tap with `checkTapArea()`.
struct CheckCircle: View {
  @Environment(\.accent) private var accent
  @Environment(\.onAccent) private var onAccent
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let on: Bool
  var body: some View {
    let pop = Motion.checkPop
    ZStack {
      Circle()
        .strokeBorder(on ? accent : Color.secondary, lineWidth: 2)
        .background(Circle().fill(on ? accent : Color.clear))
      if on {
        Image(systemName: "checkmark").font(.xs.weight(.bold)).foregroundStyle(onAccent)
      }
    }
    .frame(width: 28, height: 28)
    .animation(Motion.checkFill, value: on)
    // A small pop as it fills, no pop emptying or with Reduce Motion.
    .keyframeAnimator(initialValue: 1.0, trigger: on) { content, scale in
      content.scaleEffect(scale)
    } keyframes: { _ in
      KeyframeTrack(\.self) {
        if on && !reduceMotion {
          SpringKeyframe(pop.scale, duration: pop.up, spring: .snappy)
          SpringKeyframe(1.0, duration: pop.back, spring: .smooth)
        } else {
          LinearKeyframe(1.0, duration: 0.01)
        }
      }
    }
    // The sparkle (Settings → Appearance), on a tick that leaves the list;
    // outside the pop, so the dots aren't scaled with the circle.
    .overlay { ZingBurst(on: on) }
  }
}

extension View {
  /// A 44 pt tap area around a 28 pt `CheckCircle` that still lays out at
  /// 28 pt, so the rows around it don't move (the user's 5b, 2026-12-15).
  func checkTapArea() -> some View {
    frame(width: 44, height: 44).contentShape(Rectangle()).padding(-8)
  }
}

/// AM and PM (or Daily), then As needed: only what's left to take today.
struct SupplementSections: View {
  let home: SubstancesHome
  let now: Date
  let open: (SupplementRoute) -> Void
  /// Logs an As needed dose (with the Undo bar).
  let takeAsNeeded: (Supplement) -> Void
  /// A change to the phone's database, off the main thread; false when it
  /// failed (the view shows why).
  let write: TapWrite
  /// Which sections: "am", "pm", "asNeeded" (Substances puts each in its
  /// place in your order; Night Out shows only As needed, the lists stay
  /// behind its Supplements row).
  var parts = ["am", "pm", "asNeeded"]
  /// Substances' Edit mode: every item on a list (not only today's), tap
  /// to edit, × off the list, hold and drag to reorder, "+ Add" under each.
  var editing = false
  @Environment(\.dayMarks) private var marks
  /// A ticked item shows its check for a moment, then leaves the list.
  @State private var lingering: Set<String> = []
  /// Ticked rows fading out before they go.
  @State private var fading: Set<String> = []
  /// Ticks shown before the database's readout comes back.
  @State private var pending: [String: Bool] = [:]

  /// How long a ticked row stays, then fades, then its gap closes
  /// (`Motion.change`, 0.3 s): like Reminders (your choice, 2026-11-12;
  /// it stayed 0.8 s and went with the list's own delete before).
  static let lingerSeconds = 0.5
  static let fadeSeconds = 0.2

  /// A ticked row (its save landed): it stays a moment, fades where it is,
  /// then leaves the list and the rows below close up.
  static func leave(_ id: String, lingering: Binding<Set<String>>, fading: Binding<Set<String>>) {
    lingering.wrappedValue.insert(id)
    Task {
      try? await Task.sleep(for: .seconds(lingerSeconds))
      withAnimation(.easeOut(duration: fadeSeconds)) { _ = fading.wrappedValue.insert(id) }
      try? await Task.sleep(for: .seconds(fadeSeconds))
      withAnimation(Motion.change) { _ = lingering.wrappedValue.remove(id) }
      fading.wrappedValue.remove(id)
    }
  }

  /// A tap on a routine circle: the tick and the circle at once, in the same
  /// frame. The save runs after, off the main thread (`writeOffMain`): there
  /// it waited for a busy database and held the circle about a second
  /// (2026-11-12). The readout that agrees takes over (`settle`); a save
  /// that fails flips it back, so it never shows as saved. A second tap
  /// before then is ignored: it would act on the old state.
  static func tick(_ id: String, now on: Bool, pending: Binding<[String: Bool]>, save: @escaping () async -> Bool) {
    guard pending.wrappedValue[id] == nil else { return }
    Haptic.tap()
    pending.wrappedValue[id] = !on
    Task {
      guard await save() else { return pending.wrappedValue[id] = nil }
      // In case no readout ever agrees: the database's state after a while
      // (unless a newer tap has set the other state since).
      try? await Task.sleep(for: .seconds(3))
      if pending.wrappedValue[id] == !on { pending.wrappedValue[id] = nil }
    }
  }

  /// Drops the shown ticks the database now agrees with. The rest wait: a
  /// readout from another change can come before the save has landed.
  static func settle(_ pending: inout [String: Bool], _ home: SubstancesHome, now: Date) {
    guard !pending.isEmpty else { return }
    let ticks = Routine.ticks(home.lists, home.routineLogs(now: now), day: home.today(now: now))
    pending = pending.filter { id, on in (ticks[id] != nil) != on }
  }

  var body: some View {
    Group { sections }
      .onChange(of: home) { _, new in Self.settle(&pending, new, now: now) }
      .onAppear { Haptic.prepare() }
  }

  @ViewBuilder private var sections: some View {
    let daily = home.settings.dailyList
    let today = home.today(now: now)
    let supps = home.supplements
    let lists = home.lists
    let logs = home.routineLogs(now: now)
    let ticks = Routine.ticks(lists, logs, day: today)
    ForEach(Routine.shown(daily: daily).filter(parts.contains), id: \.self) { r in
      let list = Routine.listOf(lists, r)
      let t = Routine.listToday(list, ticks: ticks, skips: home.routine.skips, schedules: home.routine.schedules, day: today)
      let shown = editing ? list : list.filter { i in t.open.contains(i) || (ticks[i.id] != nil && lingering.contains(i.id)) }
      let title = Routine.label(r, daily: daily)
      Section {
        if list.isEmpty && !editing {
          addButton(title) { open(.addTo(r)) }
        }
        ForEach(shown) { item in
          if let s = supps.first(where: { $0.ref.same(item.ref) }) {
            if editing {
              editRow(s, removeLabel: "Remove \(s.name) from \(title)") { place(s, removingFrom: r) }
            } else {
              let tick = ticks[item.id]
              let on = pending[item.id] ?? (tick != nil)
              row(s, on: on, at: tick?.at) {
                // An untick is no log: only a tick asks on a marked day.
                marks.ask(day: tick == nil ? today : nil, .of(s)) {
                  Self.tick(item.id, now: on, pending: $pending) {
                    if let tick { return await untick(tick) }
                    guard await log(s, routine: Routine.logRoutine(r, daily: daily)) else { return false }
                    Self.leave(item.id, lingering: $lingering, fading: $fading)
                    return true
                  }
                }
              }
              .contextMenu { menu(s, removeTitle: "Remove from \(title)") { place(s, removingFrom: r) } }
              .swipeButtons(
                tick == nil
                  ? [SwipeButton("Skip today", tint: .orange) {
                    let ref = item.ref
                    Task { _ = await write { try $0.skipRoutine(ref, routine: r, day: today) } }
                  }] : [],
                fullSwipe: true
              )
              .opacity(on && fading.contains(item.id) ? 0 : 1)
            }
          }
        }
        // Hold a row and drag it, in Edit mode only (saved at once).
        .onMove(
          perform: editing
            ? { from, to in
              var ids = shown.map(\.id)
              ids.move(fromOffsets: from, toOffset: to)
              let items = Routine.withOrder(lists, r, ids: ids)
              Task { _ = await write { try $0.setRoutineItems(routine: r, items: items) } }
            } : nil)
      } header: {
        // Nothing left: no card, the words on the heading's right as
        // Nicotine's "None today" (answer 2a, 2026-11-27).
        SectionTitle(title: title) {
          if shown.isEmpty && !list.isEmpty && !editing {
            Text(t.done ? "Nothing left today" : "Nothing due today")
              .font(.sm).foregroundStyle(Color(uiColor: .secondaryLabel))
          }
        }
      } footer: {
        CardFooter {
          let skipped = t.skipped.compactMap { i in supps.first { $0.ref.same(i.ref) } }
          // One line each, a long name cut short: on one shared line they
          // wrapped into two rows (2026-11-11).
          if !skipped.isEmpty && !editing {
            VStack(alignment: .leading, spacing: 6) {
              ForEach(Array(skipped.enumerated()), id: \.element.id) { k, s in
                HStack(spacing: 4) {
                  Text("Skipped today:").fixedSize().opacity(k == 0 ? 1 : 0).accessibilityHidden(k > 0)
                  Button { open(edit(s)) } label: { Text(s.name).lineLimit(1).truncationMode(.tail) }
                    .foregroundStyle(.primary)
                  Button("Undo") {
                    Haptic.tap()
                    let ref = s.ref
                    Task { _ = await write { try $0.unskipRoutine(ref, routine: r, day: today) } }
                  }
                  .fontWeight(.medium)
                  .fixedSize()
                }
              }
            }
            .font(.sm)
            .buttonStyle(.borderless)
          }
        }
      }
      if editing && !list.isEmpty { Section { addButton(title) { open(.addTo(r)) } } }
    }
    if parts.contains("asNeeded") { asNeeded(supps: supps, lists: lists, logs: logs, today: today) }
  }

  /// As needed: one-tap tiles under its heading, as Caffeine and Nicotine
  /// (the user's call 2026-12-15), always open, nothing on the heading's
  /// right; a tile's count is today's doses, their times in Taken today.
  /// Empty, the "+ Add to As needed" button under the heading, as AM and PM.
  @ViewBuilder private func asNeeded(supps: [Supplement], lists: [RoutineItem], logs: [RoutineLog], today: String) -> some View {
    let extra = Routine.asNeeded(supps.map(\.ref), lists).compactMap { ref in supps.first { $0.ref.same(ref) } }
    if extra.isEmpty {
      Section {
        addButton("As needed") { open(.addTo("asNeeded")) }
      } header: {
        SectionTitle(title: "As needed") { EmptyView() }
      }
    } else {
      ButtonSection(title: "As needed", line: "") {
        ForEach(extra) { s in
          BigButton(
            name: s.name, sub: tileLine(s), count: Routine.asNeededCount(logs, s.ref, day: today), editing: editing,
            edit: { open(edit(s)) },
            remove: TileRemoval(
              title: "Remove from As needed", systemImage: "xmark", destructive: false,
              label: "Remove \(s.name) from As needed"
            ) { place(s, removingFrom: "asNeeded") }
          ) { marks.ask(day: today, .of(s)) { takeAsNeeded(s) } }
        }
      }
      if editing { Section { addButton("As needed") { open(.addTo("asNeeded")) } } }
    }
  }

  /// A tile's second line: the dose, then when the next one counts as late
  /// ("5 mg, late from 17:30"), on one line.
  private func tileLine(_ s: Supplement) -> String {
    [s.sub, home.lateLine(s)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
  }

  private func edit(_ s: Supplement) -> SupplementRoute {
    .edit(kind: s.product != nil ? "product" : "food", id: s.ref.key, placement: .asNeeded)
  }

  /// × and the long-press menu's Remove: off this list, never deleted. Off
  /// As needed it's on No list, still in the Library (the user's rule,
  /// 2026-11-19: deleting is only there).
  private func place(_ s: Supplement, removingFrom list: String) {
    let p = Routine.placementOf(home.lists, s.ref)
    let next = Routine.removing(p, from: list, daily: home.settings.dailyList)
    guard next != p else { return }
    Haptic.tap()
    let ref = s.ref
    Task { _ = await write { try $0.placeSupplement(ref, next) } }
  }

  /// Hold an item: Edit, and Remove from its list.
  @ViewBuilder private func menu(_ s: Supplement, removeTitle: String, remove: @escaping () -> Void) -> some View {
    Button("Edit", systemImage: "pencil") { open(edit(s)) }
    Button(removeTitle, systemImage: "xmark", action: remove)
  }

  /// An item in Edit mode: tap the name to edit it, × takes it off the list.
  private func editRow(_ s: Supplement, removeLabel: String, remove: @escaping () -> Void) -> some View {
    HStack(spacing: 12) {
      Button {
        open(edit(s))
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(s.name).fontWeight(.medium).lineLimit(1)
          Text(s.sub).font(.sm).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      Button(action: remove) {
        Image(systemName: "xmark").font(.xs.weight(.semibold))
      }
      .buttonStyle(.round)
      .accessibilityLabel(removeLabel)
    }
  }

  private func addButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button("+ Add to \(title)", action: action)
      .buttonStyle(.dashed)
      .bareRow()
  }

  private func row(_ s: Supplement, on: Bool, at: String?, tap: @escaping () -> Void) -> some View {
    HStack(spacing: 12) {
      Button(action: tap) {
        CheckCircle(on: on).checkTapArea()
      }
        .buttonStyle(.borderless)
        .accessibilityLabel(s.name)
        .accessibilityAddTraits(on ? .isSelected : [])
      Button {
        open(edit(s))
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          // A ticked name greys while the row lingers.
          Text(s.name).fontWeight(.medium).lineLimit(1)
            .foregroundStyle(on ? .secondary : .primary)
            .animation(Motion.change, value: on)
          Text(s.sub).font(.sm).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if let at, let d = Timestamp.parse(at) {
        Text(Format.clock(d)).font(.sm).foregroundStyle(.secondary).monospacedDigit()
      }
    }
  }

  private func log(_ s: Supplement, routine: String) async -> Bool {
    await Self.log(s, routine: routine, home: home, write: write)
  }

  private func untick(_ tick: RoutineLog) async -> Bool { await Self.untick(tick, write: write) }

  /// A tick logs one dose now on that list; the circle is the undo
  /// (here and on Today).
  static func log(_ s: Supplement, routine: String, home: SubstancesHome, write: TapWrite) async -> Bool {
    let n = Date()
    let at = isoString(ms: epochMs(n))
    if let p = s.product { return await write { _ = try $0.logIntake(product: p, at: at, routine: routine) } }
    if let f = s.food {
      let day = home.dayOf(epochMs(n), now: n)
      return await write { _ = try $0.logExact(food: f, at: at, day: day, routine: routine) }
    }
    return false
  }

  /// Takes a tick back: its log is removed.
  static func untick(_ tick: RoutineLog, write: TapWrite) async -> Bool {
    let kind: SubstanceLogRow.Kind = tick.kind == .food ? .food : .intake
    let id = tick.id
    return await write { try $0.removeLog(kind: kind, id: id) }
  }
}
