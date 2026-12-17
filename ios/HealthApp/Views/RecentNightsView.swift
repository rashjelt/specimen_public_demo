// Recent nights' own screen (substances tab plan step C, 2026-12-15): one
// card of the nights, each opening its night summary, as Gym's Recent
// sessions. Pushed on Substances from the Night out sheet's row.
import HealthCore
import HealthData
import SwiftUI

struct RecentNightsView: View {
  let session: UserSession
  @State private var rows: [RecentNight]

  /// `first`: the tab's copy, drawn as the screen slides in.
  init(session: UserSession, first: SubstancesHome) {
    self.session = session
    _rows = State(initialValue: first.recent)
  }

  var body: some View {
    CardList {
      Section {
        if rows.isEmpty {
          Text("No recent nights.").foregroundStyle(.secondary)
        }
        ForEach(rows) { r in
          NavigationLink {
            NightSummaryView(session: session, day: r.day)
          } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(Format.dayLabel(r.day)).fontWeight(.medium)
              if !r.detail.isEmpty { Text(r.detail).font(.sm).foregroundStyle(.secondary).lineLimit(1) }
            }
          }
          .rowPadding(10)
        }
      }
    }
    .inlineTitle("Recent nights")
    // A night deleted from its summary leaves the list on the way back.
    .task {
      _ = await ReadoutFeed.run(session.readouts.substancesHome(), name: "recentNights", hadValue: true) { value in
        withAnimation(Motion.change) { rows = value.recent }
      }
    }
  }
}
