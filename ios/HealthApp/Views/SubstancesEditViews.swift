// Substances' Edit mode (2026-11-19, the user's design): one Edit button
// next to Library. In Edit mode each category has "+ Add", each item a ×
// and a tap to edit it, AM and PM items drag, and an Order card on top
// drags the sections, kept on this phone. The list editors it replaced
// were behind an Edit on each section.
import HealthCore
import HealthData
import SwiftUI

/// "+ Add to AM" (or PM, or As needed): your supplements not on it yet, a
/// tap puts one there at once (No list's for As needed); or a new one.
struct AddToListView: View {
  let session: UserSession
  let home: SubstancesHome
  /// "am", "pm" or "asNeeded".
  let list: String
  let open: (SupplementRoute) -> Void
  let done: () -> Void
  @Environment(\.accent) private var accent
  @State private var error: String?

  var body: some View {
    let daily = home.settings.dailyList
    let title = list == "asNeeded" ? "As needed" : Routine.label(list, daily: daily)
    let candidates = home.supplements.compactMap { s -> (Supplement, Placement)? in
      let p = Routine.placementOf(home.lists, s.ref)
      let fits = list == "asNeeded" ? p == Placement.none : Routine.adding(p, to: list, daily: daily) != p
      return fits ? (s, p) : nil
    }
    CardList {
      if let error { Section { Text(error).foregroundStyle(.red) } }
      Section {
        if candidates.isEmpty {
          Text(list == "asNeeded" ? "No supplements on No list." : "All your supplements are on \(title).")
            .foregroundStyle(.secondary)
        }
        ForEach(candidates, id: \.0.id) { s, p in
          Button {
            add(s, from: p, daily: daily)
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(s.name).fontWeight(.medium).lineLimit(1)
                Text("\(Routine.placementLabel(p, daily: daily)), \(s.sub)").font(.sm).foregroundStyle(.secondary)
                  .monospacedDigit()
              }
              Spacer()
              Text("Add").font(.sm.weight(.medium)).foregroundStyle(accent)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      Section {
        Button("+ New supplement") {
          open(.edit(kind: "product", id: nil, placement: list == "asNeeded" ? .asNeeded : list == "pm" ? .pm : .am))
        }
        .frame(maxWidth: .infinity)
        .fontWeight(.semibold)
      }
    }
    .inlineTitle("Add to \(title)")
    .navigationBarBackButtonHidden()
    .sheetButtons(confirm: SheetButton("Done", action: done))
  }

  private func add(_ s: Supplement, from p: Placement, daily: Bool) {
    do {
      try session.write { try $0.placeSupplement(s.ref, Routine.adding(p, to: list, daily: daily)) }
      Haptic.tap()
      error = nil
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
    }
  }
}

/// Rows held and dragged into a new order: Substances' Edit mode's first
/// card (the screen's sections, kept on this phone) and a template's
/// Reorder (2026-11-24).
struct OrderCard: View {
  /// The rows in their order now, with their names.
  let shown: [(key: String, name: String)]
  var title = "Order"
  var hint = "Hold a row and drag it to move that part of the screen. Below, tap an item to edit it, or × to remove it."
  let move: (IndexSet, Int) -> Void

  var body: some View {
    Section {
      ForEach(shown, id: \.key) { s in
        HStack {
          Text(s.name)
          Spacer()
          Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).accessibilityHidden(true)
        }
      }
      .onMove(perform: move)
    } header: {
      SectionTitle(title: title) { EmptyView() }
    } footer: {
      CardFooter { Text(hint) }
    }
  }
}
