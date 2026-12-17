// A row's chevron says what it does (1A, 2026-11-24): a row that opens in
// place has `Chevron` on the right, down when closed and up when open; a
// row that opens a screen or sheet has `ScreenChevron`. No row shows both.
// iOS draws its own on a NavigationLink row. Here too: the title that
// opens and closes a card.
import SwiftUI

/// Down closed, up open; grey.
struct Chevron: View {
  let open: Bool
  var body: some View {
    // One chevron that turns with the opening, so it never swaps at once;
    // on its own curve, as an opener inside its own row changes with no
    // animation (`Motion.appear`).
    Image(systemName: "chevron.down")
      .font(.xs.weight(.semibold))
      .animation(Motion.openClose(opening: open)) { $0.rotationEffect(.degrees(open ? 180 : 0)) }
      .foregroundStyle(.secondary)
      // Drawing only: "down" would be read even when open.
      .accessibilityHidden(true)
  }
}

/// The right chevron of a row that opens a screen or a sheet, last on the
/// right: Food's meal row's look.
struct ScreenChevron: View {
  var body: some View {
    Image(systemName: "chevron.right").font(.xs).foregroundStyle(.tertiary).accessibilityHidden(true)
  }
}

/// A card that opens and closes on its title row (2026-11-13; Substances'
/// Recent nights and Taken today): RecentWeighIns' pattern. Medium, as Food's openers (10a).
struct OpenCloseTitle: View {
  let title: String
  @Binding var open: Bool

  var body: some View {
    Button {
      Motion.toggle($open)
    } label: {
      HStack {
        Text(title).fontWeight(.medium)
        Spacer()
        Chevron(open: open)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .rowPadding(14)
  }
}
