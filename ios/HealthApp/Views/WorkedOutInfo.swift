// How it's worked out: an ⓘ at the top right of each Insights card (and
// Train's deload card there), level with its first line, opening the
// method in a sheet. The user's pick 2026-11-27, replacing the opener line
// under each card, whose space around it they found too much.
import SwiftUI

/// A card's first line (or first block of text) with the ⓘ at its right.
/// The sheet is on the card (`workedOutSheet`): the first line changes
/// with the card's state.
struct InfoLine<Line: View>: View {
  @Binding var open: Bool
  @ViewBuilder let line: () -> Line

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      // Wraps: in a List row the line beside the ⓘ was cut ("(fairly r…", 2026-11-27).
      line().fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      InfoButton(open: $open)
    }
  }
}

/// The ⓘ alone, for a title row that lays it out itself (`ChoiceGrid`).
struct InfoButton: View {
  @Binding var open: Bool

  var body: some View {
    Button {
      open = true
    } label: {
      Image(systemName: "info.circle")
        .font(.lg)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        // The 44 pt tap area spills into the margins instead of making the line taller.
        .padding(-11)
    }
    .buttonStyle(InfoStyle())
    .accessibilityLabel("How it's worked out")
  }
}

/// Grey, 0.6 when pressed (DESIGN.md "Buttons").
private struct InfoStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(.secondary)
      .opacity(configuration.isPressed ? 0.6 : 1)
  }
}

extension EnvironmentValues {
  /// The colour of explanation points (`HowPoints`, Substances and sleep's
  /// What else differs): grey as a footnote on a page, primary in the How
  /// it's worked out sheet, where they are all there is to read and grey
  /// was 3.45:1 on white (Neon, the user's answer 1a, 2026-11-27).
  @Entry var pointsStyle: HierarchicalShapeStyle = .secondary
}

extension View {
  /// The ⓘ about a whole pushed screen: iOS's glass button at the top
  /// right, the back button's twin, a plain "i" (a ringed one would be a
  /// circle in a circle). The user's pick 2026-11-27, for Substances and
  /// sleep, where an ⓘ on the Substance title read as help for the picker.
  func infoBarButton(open: Binding<Bool>) -> some View {
    toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          open.wrappedValue = true
        } label: {
          Image(systemName: "info")
        }
        // The back button's colour, not the accent.
        .tint(.primary)
        .accessibilityLabel("How it's worked out")
      }
    }
  }

  /// The sheet the ⓘ opens: as tall as its text when that is short, else
  /// half height and pulled up.
  func workedOutSheet<C: View>(open: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
    sheet(isPresented: open) { WorkedOutSheet(open: open, content: content) }
  }
}

/// A short explanation left the half-height sheet about 40 % empty, and it
/// still pulled up to a blank full screen (Neon, the user's answer 4a,
/// 2026-11-27).
private struct WorkedOutSheet<Content: View>: View {
  @Binding var open: Bool
  @ViewBuilder let content: () -> Content
  /// The text's own height: it decides short or long. Not the list's: its
  /// height is a guess until the row is laid out, and a long sheet that
  /// took the guess stayed 150 pt tall (2026-11-27).
  @State private var textHeight: CGFloat?
  /// The list's whole height with the bar above it, the short sheet's height.
  @State private var listHeight: CGFloat?
  /// Up to this much text the sheet fits it (about 400 pt with the bar and
  /// the card's margins, under a half-height sheet on every phone); taller
  /// ones keep half and full height.
  private static var tallestText: CGFloat { 240 }

  var body: some View {
    SheetScaffold(title: "How it's worked out", cancel: SheetButton("Close") { open = false }) {
      CardList {
        content().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
      }
      .environment(\.pointsStyle, .primary)
      .onScrollGeometryChange(for: CGFloat.self) { ($0.contentSize.height + $0.contentInsets.top).rounded(.up) } action: { _, new in
        listHeight = new
      }
    }
    .presentationDetents(detents)
  }

  private var detents: Set<PresentationDetent> {
    guard let textHeight, textHeight <= Self.tallestText, let listHeight else { return [.medium, .large] }
    return [.height(listHeight)]
  }
}

/// Substances and sleep's sheet: the card's own details (`extra`), then How
/// text's explanations.
struct WorkedOutPoints<Extra: View>: View {
  let ids: [String]
  @ViewBuilder let extra: () -> Extra

  var body: some View {
    let list = ids.compactMap { HowText.explanations[$0] }
    VStack(alignment: .leading, spacing: 12) {
      extra()
      ForEach(Array(list.enumerated()), id: \.offset) { _, e in
        VStack(alignment: .leading, spacing: 4) {
          if list.count > 1 { Text(e.title).font(.sm.weight(.medium)) }
          HowPoints(items: e.items)
        }
      }
    }
  }
}
