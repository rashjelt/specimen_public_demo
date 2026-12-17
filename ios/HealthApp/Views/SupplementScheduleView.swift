// Substances' Supplement schedule (own screens step 4, 2026-11-26): a row
// on Substances and its own screen. It opened in place until then, 877 pt
// at 7 days and 1 458 at 14 against a 742 pt page, and a List runs an
// opening that tall too fast (docs/own-screens-plan.md).
import HealthCore
import HealthData
import SwiftUI

/// What the AM and PM lists hold for the coming days, from tomorrow, to
/// pack for a trip: the doses to take along, then day by day. As needed
/// isn't scheduled.
struct SupplementScheduleView: View {
  let session: UserSession
  @State private var home: SubstancesHome
  @State private var span = 7
  @State private var now = Date()
  /// A supplement's edit sheet, opened from its name.
  @State private var route: SupplementRoute?
  @Environment(\.scenePhase) private var scenePhase

  /// `first`: Substances' copy, drawn as the screen slides in.
  init(session: UserSession, first: SubstancesHome) {
    self.session = session
    _home = State(initialValue: first)
  }

  var body: some View {
    let daily = home.settings.dailyList
    let tomorrow = FoodDay.addDays(home.today(now: now), 1)
    let supps = home.supplements
    let items = home.lists
    let days = Routine.comingDays(items, home.routine.schedules, from: tomorrow, days: span)
    CardList {
      Section {
        WebSegmented(selection: $span, options: [3, 7, 14].map { ($0, "\($0) days") })
      }
      .bareRow()
      if items.isEmpty {
        Section {
          Text(daily ? "Nothing on the Daily list." : "Nothing on AM or PM.").font(.sm).foregroundStyle(.secondary)
        }
      } else {
        Section(heading: "To be taken in the next \(span) days") {
          ForEach(Routine.dosesToPack(days), id: \.ref.key) { x in
            HStack {
              name(x.ref, supps).fontWeight(.medium)
              Spacer()
              Text("\(x.doses) dose\(x.doses == 1 ? "" : "s")").font(.sm).monospacedDigit()
            }
          }
        }
        Section(heading: "Day by day") {
          ForEach(days, id: \.day) { d in
            VStack(alignment: .leading, spacing: 2) {
              Text(d.day == tomorrow ? "Tomorrow" : Format.dayLabel(d.day)).fontWeight(.medium).monospacedDigit()
              if d.am.isEmpty && d.pm.isEmpty {
                Text("Nothing due").foregroundStyle(.secondary)
              } else {
                ForEach([(Routine.label("am", daily: daily), d.am), ("PM", d.pm)].filter { !$0.1.isEmpty }, id: \.0) { label, xs in
                  Text("\(label): \(xs.compactMap { i in supps.first { $0.ref.same(i.ref) }?.name }.joined(separator: ", "))")
                    .foregroundStyle(.secondary)
                }
              }
            }
            .font(.sm)
          }
        }
      }
    }
    .inlineTitle("Supplement schedule")
    // Back from the background a day later, "Tomorrow" would be a day off
    // until something else redrew the screen (as Substances' lines).
    .onChange(of: scenePhase) { _, phase in if phase == .active { now = Date() } }
    .sheet(isPresented: Binding(get: { route != nil }, set: { if !$0 { route = nil } })) {
      if let route { SupplementFlow(session: session, first: home, route: route) { self.route = nil } }
    }
    .task {
      // A stop keeps Substances' copy on screen and only logs (answer 1a).
      _ = await ReadoutFeed.run(session.readouts.substancesHome(), name: "supplementSchedule", hadValue: true) { home = $0 }
    }
  }

  private func name(_ ref: ItemRef, _ supps: [Supplement]) -> some View {
    let s = supps.first { $0.ref.same(ref) }
    return Button(s?.name ?? "") {
      if let s { route = .edit(kind: s.product != nil ? "product" : "food", id: s.ref.key, placement: .asNeeded) }
    }
    .buttonStyle(.plain)
    .lineLimit(1)
  }
}
