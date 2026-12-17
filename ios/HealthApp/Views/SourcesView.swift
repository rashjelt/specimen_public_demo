// Insights → How the app works → Sources (the user's request, 2026-11-24):
// what each science number in the app's text rests on, a closed group per
// How area and a closed row per number, with search. The list is
// HealthCore's ScienceSources.
import HealthCore
import SwiftUI

struct SourcesView: View {
  @State private var query = ""

  var body: some View {
    let areas = ScienceSources.matching(query)
    CardList {
      ForEach(areas) { a in
        // Searching opens the groups that match.
        InsightGroup(title: a.title, startOpen: !query.isEmpty) {
          ForEach(a.sources) { s in
            InsightRows(title: s.title, value: s.value) { SourceDetail(source: s) }
          }
        }
      }
    }
    .overlay {
      if areas.isEmpty { ContentUnavailableView.search(text: query) }
    }
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search sources")
    .navigationTitle("Sources")
  }
}

/// An opened number: its kind, what it rests on, then each source as a link.
private struct SourceDetail: View {
  let source: ScienceSource

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(source.kind.rawValue).font(.sm.weight(.medium))
      Text(source.basis)
        .font(.sm)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(source.studies, id: \.self) { st in
        if let url = URL(string: st.url) { SourceLink(name: st.name, url: url) }
      }
    }
  }
}

/// A link to a web page: accent text and an arrow; opens Safari. Borderless,
/// so each link in a row takes its own tap.
struct SourceLink: View {
  let name: String
  let url: URL

  var body: some View {
    Link(destination: url) {
      HStack(spacing: 4) {
        Text(name)
        Image(systemName: "arrow.up.right").font(.xs)
      }
      .font(.sm.weight(.medium))
      .foregroundStyle(.tint)
      .frame(minHeight: 32)
      .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
  }
}
