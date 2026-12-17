// Substances' building blocks (step 5a): the titled grid of big one-tap
// buttons (Caffeine, Nicotine, Alcohol and As needed) and the time and mg
// sheets. Split from SubstancesView.swift (2026-11-19) to keep files small.
import HealthCore
import HealthData
import SwiftUI

/// A titled grid of big buttons with its line ("Today 160 mg, mostly
/// cleared by 22:40"); always open (the user's call 2026-12-15: Alcohol and
/// As needed closed on their titles before).
struct ButtonSection<Content: View>: View {
  let title: String
  let line: String
  /// No buttons (none in the Library): the title alone, no empty row.
  var isEmpty = false
  @ViewBuilder let content: () -> Content

  var body: some View {
    Section {
      if !isEmpty {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
          content()
        }
        .bareRow()
      }
    } header: {
      SectionTitle(title: title) {
        Text(line).font(.sm).foregroundStyle(Color(uiColor: .secondaryLabel)).monospacedDigit()
      }
    }
  }
}

/// The second item of a tile's hold menu, and what its × in Edit mode
/// does: Delete (to Library's Deleted) for caffeine, nicotine and drinks;
/// "Remove from As needed" for a supplement, never red, as removing never
/// deletes (the user's rule, 2026-11-19).
struct TileRemoval {
  let title: String
  let systemImage: String
  let destructive: Bool
  /// The ×'s accessibility label.
  let label: String
  let action: () -> Void

  static func delete(_ name: String, action: @escaping () -> Void) -> TileRemoval {
    TileRemoval(title: "Delete", systemImage: "trash", destructive: true, label: "Delete \(name)", action: action)
  }
}

/// Big, high-contrast, one tap: built for a loud, dark room.
struct BigButton: View {
  /// The count badge's width with its padding from the tile's edge (8 +
  /// 6 + at least 24 + 6) less the tile's own 16 pt, plus 4 pt of air: a
  /// long name stays clear of the badge (the user's 4a, 2026-12-15). Kept
  /// free only while the badge or Edit mode's × shows: held always, it broke
  /// a long one-word name mid-word on a tile with room (the user found it, 2026-12-15).
  static let nameTrailing: CGFloat = 32
  /// With the badge showing, a long name first shrinks this far, then wraps,
  /// so a tap doesn't make the tile taller (the user's choice, 2026-12-15).
  static let nameShrink: CGFloat = 0.85

  let name: String
  let sub: String
  let count: Double
  /// Substances' Edit mode: a tap edits, a × removes, no count.
  var editing = false
  /// Hold the button (or tap it in Edit mode): its form.
  var edit: (() -> Void)?
  var remove: TileRemoval?
  let action: () -> Void
  @Environment(\.onAccent) private var onAccent

  /// The count badge or Edit mode's × sits in the top right corner.
  private var cornerTaken: Bool { editing ? remove != nil : count > 0 }

  var body: some View {
    Button {
      if editing, let edit { return edit() }
      Haptic.tap()
      action()
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.base.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
          .minimumScaleFactor(cornerTaken ? Self.nameShrink : 1)
          .padding(.trailing, cornerTaken ? Self.nameTrailing : 0)
        Text(sub).font(.xs).foregroundStyle(.secondary).monospacedDigit().multilineTextAlignment(.leading)
      }
      // 40 pt tall at least, and as tall as its row's tallest tile (a name
      // on two lines made one tile taller than its neighbour), as Today's tiles.
      .frame(maxWidth: .infinity, minHeight: 40, maxHeight: .infinity, alignment: .topLeading)
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .cardBackground()
      .overlay(alignment: .topTrailing) {
        if count > 0 && !editing {
          Text(Format.kg(count))
            .font(.sm.weight(.bold))
            .monospacedDigit()
            .frame(minWidth: 24, minHeight: 20)
            .padding(.horizontal, 6)
            .background(Capsule().fill(.tint))
            .foregroundStyle(onAccent)
            .contentTransition(.numericText(value: count))
            .padding(8)
        }
      }
      .animation(Motion.change, value: count)
    }
    .buttonStyle(.press)
    .foregroundStyle(.primary)
    .overlay(alignment: .topTrailing) {
      if editing, let remove {
        Button(action: remove.action) {
          Image(systemName: "xmark").font(.xs.weight(.semibold))
        }
        .buttonStyle(.round)
        .padding(6)
        .accessibilityLabel(remove.label)
      }
    }
    // Hold it: Edit and Delete (the user's ask, 2026-11-19), or Remove.
    .contextMenu {
      if let edit { Button("Edit", systemImage: "pencil", action: edit) }
      if let remove {
        Button(remove.title, systemImage: remove.systemImage, role: remove.destructive ? .destructive : nil, action: remove.action)
      }
    }
  }
}

/// Pick a time (the wheel); it means the latest such time up to `max`.
struct TimeSheet: View {
  let title: String
  let min: Double
  let max: Double
  let defaultMs: Double
  let onPick: (Double) -> Void
  let onClose: () -> Void
  @State private var picked = Date()

  var body: some View {
    let hhmm = Format.clock(picked)
    let t = NightsOut.instantAtClock(hhmm, now: max)
    let ok = t.map { $0 >= min && $0 <= max + 60_000 } ?? false
    SheetScaffold(
      title: title, cancel: SheetButton("Close", action: onClose),
      confirm: SheetButton("Done", disabled: !ok) { if let t, ok { onPick(t) } }, medium: true
    ) {
      CardList {
        DatePicker("Time", selection: $picked, displayedComponents: .hourAndMinute)
          .datePickerStyle(.wheel)
          .labelsHidden()
          .environment(\.timeZone, FoodDay.timeZone)
          .frame(maxWidth: .infinity)
        if !ok {
          Text("Pick a time between \(Format.clock(dateFromMs(min))) and \(max > epochMs(Date()) + 60_000 ? Format.clock(dateFromMs(max)) : "now").")
            .foregroundStyle(.red)
        }
      }
      .onAppear { picked = dateFromMs(Swift.min(max, Swift.max(min, defaultMs))) }
    }
  }
}

/// Caffeine typed in mg (pills, a coffee you know the strength of).
struct MgSheet: View {
  let product: IntakeProduct
  let onLog: (Double) -> Void
  let onClose: () -> Void
  @State private var mg = ""

  var body: some View {
    let v = Format.parseDecimal(mg) ?? .nan
    let tooPrecise = v.isFinite ? LoggedInput.doseError(v) : nil
    let ok = v > 0 && v <= 1000 && tooPrecise == nil
    SheetScaffold(title: product.name, cancel: SheetButton("Close", action: onClose), medium: true) {
      CardList {
        HStack {
          ForEach([50.0, 100, 200], id: \.self) { x in
            Button("\(Format.metric(x)) mg") { mg = Format.kg(x) }
              .buttonStyle(.chip)
              .frame(maxWidth: .infinity)
          }
        }
        TextField("mg", text: $mg)
          .keyboardType(.decimalPad)
          .font(.xl3.weight(.semibold))
          .multilineTextAlignment(.center)
        if let tooPrecise { Text(tooPrecise).font(.sm).foregroundStyle(.red) }
      }
      .thumbAction("Log\(ok ? " \(Format.metric(v)) mg" : "")", disabled: !ok) { onLog(v) }
      .onAppear { mg = Format.kg(product.defaultDose) }
    }
  }
}
