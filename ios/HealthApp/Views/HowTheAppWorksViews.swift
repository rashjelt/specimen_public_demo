// How the app works (step 7b): the section under Insights' analyses, how
// the parts fit and each area's page. The short text is in HowText.swift,
// the full detail in docs/how-the-app-works.md. Insights' ⓘ and its sheet:
// WorkedOutInfo.swift.
import HealthCore
import HealthData
import SwiftUI

/// Bulleted points in the secondary colour; primary in the How it's worked
/// out sheet (`pointsStyle`).
struct HowPoints: View {
  let items: [String]
  @Environment(\.pointsStyle) private var pointsStyle
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ForEach(items, id: \.self) { t in
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text("•")
          Text(t).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .font(.sm)
    .foregroundStyle(pointsStyle)
  }
}

/// The overview: what the app does and how its numbers feed each other.
struct HowItFitsView: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      (Text("One app for the four things that move each other: ") + Text("food, training, body and sleep").bold()
        + Text(
          ". You log what you do; Oura measures how you recover; the app connects the two into today's goal and honest answers about you."
        ))
      VStack(alignment: .leading, spacing: 10) {
        ForEach(HowText.loops, id: \.title) { l in
          VStack(alignment: .leading, spacing: 2) {
            Text(l.title).font(.sm.weight(.semibold))
            Text(l.text).font(.sm).foregroundStyle(.primary.opacity(0.7))
          }
        }
      }
      VStack(alignment: .leading, spacing: 4) {
        Text("How it thinks").font(.sm.weight(.semibold))
        ForEach(HowText.principles, id: \.self) { p in
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("•")
            Text(p)
          }
          .font(.sm)
          .foregroundStyle(.primary.opacity(0.7))
        }
      }
    }
  }
}

/// The card under the analyses on Insights, under its heading (12a): What
/// this app fixes and the overview, then a row per area; in the demo, last,
/// What's not in the demo (open). Under it, the Sources button (its page is
/// pushed by InsightsView, outside the list).
struct HowTheAppWorksSection: View {
  let demo: Bool
  @Binding var showSources: Bool

  var body: some View {
    InsightHeading("How the app works") {
      InsightRows(title: "What this app fixes", value: nil) { AppFixesView() }
      InsightRows(title: "How it all fits together", value: nil) { HowItFitsView() }
      ForEach(HowText.areas.filter { demo || $0.id != "demo" }) { a in
        NavigationLink {
          HowAreaView(area: a, openTopic: a.id == "demo" ? "left-out" : nil)
        } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(a.title).fontWeight(.medium)
            Text(a.topics.map(\.title).joined(separator: ", ")).font(.xs).foregroundStyle(.secondary).lineLimit(1)
          }
        }
      }
    }
    Section {
      Button("Sources") { showSources = true }.buttonStyle(.card)
    }
    .bareRow()
  }
}

/// One area: its topics as closed rows; `openTopic` opens one (a link from the night summary).
struct HowAreaView: View {
  let area: HowArea
  let openTopic: String?

  var body: some View {
    CardList {
      Section {
        Text(area.intro).font(.sm).foregroundStyle(.secondary)
      } header: {
        CardHeader {
          Text("How the app works")
        }
      }
      ForEach(area.topics) { t in
        InsightSubject(title: t.title, value: nil, startOpen: t.id == openTopic) {
          HowPoints(items: t.items)
        }
      }
    }
    .navigationTitle(area.title)
  }
}
