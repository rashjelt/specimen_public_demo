// A supplement sheet (SupplementViews.swift has the lists it shows): its
// route, what it pushes, and a tick's write off the main thread.
import HealthCore
import HealthData
import SwiftUI

/// A supplement tick's write, off the main thread (`UserSession.writeOffMain`);
/// false when it failed (the screen shows why).
typealias TapWrite = (_ change: @escaping @Sendable (LocalDatabase) throws -> Void) async -> Bool

/// A supplement sheet: a route, and what it pushes (Back pops; at the root, Done closes).
struct SupplementFlow: View {
  let session: UserSession
  let route: SupplementRoute
  let close: () -> Void
  @State private var path: [SupplementRoute] = []
  @State private var home: SubstancesHome?
  @State private var undo: (kind: SubstanceLogRow.Kind, id: String, name: String)?
  @State private var error: String?

  /// `first`: the opener's copy, drawn as the sheet comes up (no spinner
  /// until the readout has been read again).
  init(session: UserSession, first: SubstancesHome? = nil, route: SupplementRoute, close: @escaping () -> Void) {
    self.session = session
    self.route = route
    self.close = close
    _home = State(initialValue: first)
  }

  var body: some View {
    NavigationStack(path: $path) {
      Group {
        if let home { screen(route, home, root: true) } else { ProgressView() }
      }
      .navigationDestination(for: SupplementRoute.self) { r in
        if let home { screen(r, home, root: false) }
      }
    }
    .task {
      // Every opener passes its copy: a stop keeps it and only logs (answer 1a).
      _ = await ReadoutFeed.run(session.readouts.substancesHome(), name: "supplementFlow", hadValue: home != nil) { home = $0 }
    }
    .dayMarks(session)
  }

  private func done(_ root: Bool) {
    if root { close() } else if !path.isEmpty { path.removeLast() }
  }

  @ViewBuilder private func screen(_ r: SupplementRoute, _ home: SubstancesHome, root: Bool) -> some View {
    let today = home.today(now: Date())
    switch r {
    case .lists:
      CardList {
        if let error { Section { Text(error).foregroundStyle(.red) } }
        SupplementSections(
          home: home, now: Date(), open: { path.append($0) },
          takeAsNeeded: { s in takeAsNeeded(s, home) }, write: tapWrite)
        if let u = undo {
          Section {
            HStack {
              Text("\(u.name) logged").lineLimit(1)
              Spacer()
              Button("Undo") {
                write { try $0.removeLog(kind: u.kind, id: u.id) }
                undo = nil
              }
              .fontWeight(.semibold)
            }
          }
        }
      }
      .inlineTitle("Supplements")
      .sheetButtons(confirm: SheetButton("Done", action: close))
    case .addTo(let list):
      AddToListView(session: session, home: home, list: list, open: { path.append($0) }, done: { done(root) })
    case .edit(let kind, let id, let placement):
      SupplementEditorView(
        session: session, kind: kind, product: id.flatMap { i in home.products.first { $0.id == i } },
        food: id.flatMap { i in home.foods.first { $0.id == i } }, routine: home.routine, daily: home.settings.dailyList,
        today: today, placement: placement, done: { done(root) })
    }
  }

  private func takeAsNeeded(_ s: Supplement, _ home: SubstancesHome) {
    let n = Date()
    let at = isoString(ms: epochMs(n))
    if let p = s.product {
      if let id = write({ try $0.logIntake(product: p, at: at) }) { undo = (.intake, id, p.name) }
    } else if let f = s.food {
      if let id = write({ try $0.logExact(food: f, at: at, day: home.dayOf(epochMs(n), now: n)) }) { undo = (.food, id, f.name) }
    }
  }

  private func tapWrite(_ change: @escaping @Sendable (LocalDatabase) throws -> Void) async -> Bool {
    error = await session.saveOffMain(change)
    return error == nil
  }

  @discardableResult
  private func write<T>(_ change: (LocalDatabase) throws -> T) -> T? {
    let saved = session.save(change)
    error = saved.error
    return saved.value
  }
}
