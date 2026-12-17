// Food's Micronutrients (4b, 2026-11-24): the row on the day and its own
// screen, each class under a plain heading over its own card, a nutrient
// opening its sources in place. It opened in place on Food until then,
// taller than a screen once a few classes were open.
import HealthCore
import HealthData
import SwiftUI

/// Food's Micronutrients row, opening the day's screen. Always there (your
/// rule, 2026-11-11: it came and went with a ticked supplement); the
/// ingredient count only once food is logged.
struct DayMicros: View {
  let entries: [LoggedEntry]
  let open: () -> Void
  @AppStorage(FoodSettings.ingredientCount) private var showCount = true

  var body: some View {
    let items = entries.flatMap(\.items)
    Section {
      Button(action: open) {
        HStack {
          Text("Micronutrients").fontWeight(.medium)
          Spacer()
          if showCount, !items.isEmpty {
            Text("\(items.filter(\.microsCovered).count)/\(items.count) ingredients").font(.sm).foregroundStyle(.secondary)
          }
          ScreenChevron()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .rowPadding(16)
    }
  }
}

/// A day's micronutrients from ingredients that have them, plus the day's
/// supplements; tap one for where it came from (amount and share). The
/// totals and sources come worked out with the readout (`FoodHome.micros`),
/// so the screen doesn't sum the day again.
struct DayMicrosView: View {
  let session: UserSession
  let first: FoodHome
  let day: String

  var body: some View {
    FoodLive(session: session, first: first) { home in
      DayMicrosList(
        entries: home.entries.filter { $0.day == day }, supplements: home.supplements[day] ?? [],
        micros: home.micros(day))
    }
    .inlineTitle("Micronutrients")
  }
}

private struct DayMicrosList: View {
  let entries: [LoggedEntry]
  let supplements: [FoodHome.NamedMicros]
  let micros: [MicroWithSources]
  @State private var shown: String?

  var body: some View {
    let fromSupplements =
      supplements.contains { $0.micros.contains { $0.amount > 0 } }
      || entries.contains { e in e.items.contains { $0.substance == "supplement" && !$0.micros100.isEmpty } }
    let groups = Micros.grouped(micros, key: \.micro.key, name: \.micro.name)
    CardList {
      if micros.isEmpty {
        Section { Text("Nothing with micronutrients logged yet.").font(.sm).foregroundStyle(.secondary) }
      }
      ForEach(Array(groups.enumerated()), id: \.element.group) { i, g in
        Section {
          ForEach(g.items, id: \.micro.key) { row($0) }
        } header: {
          CardHeader { Text(g.group.label) }
        } footer: {
          if fromSupplements, i == groups.count - 1 { CardFooter { Text("Includes supplements.") } }
        }
      }
    }
  }

  /// A nutrient as in Food's card, with the opener's chevron.
  @ViewBuilder private func row(_ m: MicroWithSources) -> some View {
    let isShown = shown == m.micro.key
    Button {
      withAnimation(Motion.openClose(opening: !isShown)) { shown = isShown ? nil : m.micro.key }
    } label: {
      HStack {
        Text(m.micro.name)
        Spacer()
        Text("\(Format.amount(m.micro.amount)) \(m.micro.unit)").monospacedDigit()
        Chevron(open: isShown)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .font(.sm)
    // CardList's 12, not the 6 it had in Food's card: on a screen of its
    // own a row is a 44 pt tap.
    .rowPadding(12)
    .accessibilityAddTraits(isShown ? .isSelected : [])
    .listRowSeparator(isShown ? .hidden : .automatic, edges: .bottom)
    // Its sources as rows of their own: inside the nutrient's row, the row
    // grew around them and the name jumped (your find, 2026-11-18).
    if isShown {
      ForEach(Array(m.sources.enumerated()), id: \.element.name) { i, s in
        HStack {
          Text(s.name).lineLimit(1)
          Spacer()
          Text("\(Format.amount(s.amount)) \(m.micro.unit), \(Format.num(s.share * 100)) %").monospacedDigit()
          // The chevron's room, so the amounts end where the nutrient's do.
          Chevron(open: false).hidden()
        }
        .font(.xs)
        .foregroundStyle(.secondary)
        .padding(.leading, 12)
        .rowPadding(top: 0, bottom: i == m.sources.count - 1 ? 6 : 0)
        .listRowSeparator(.hidden, edges: i == m.sources.count - 1 ? .top : .all)
      }
    }
  }
}
