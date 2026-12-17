// A pushed screen's own top row, in place of the system's navigation bar
// (the user's 2026-11-25): the system bar kept a band of its own at the top
// (the hidden clock's room, its indicators) and pushed the title and the
// content down. The back chevron, an accessory beside it (rest over's time on
// a set), the title on the right. A first screen's title is its list's first
// row instead (`WatchList(title:)`).
import SwiftUI

struct WatchTopBar<Accessory: View>: View {
  let title: String
  @ViewBuilder var accessory: Accessory
  @Environment(\.watchBack) private var back

  var body: some View {
    HStack(spacing: 0) {
      Button {
        back()
      } label: {
        // The chevron alone (no circle: the display's corner cut it), drawn
        // `topRowSide` in; its tap area runs to the screen's left edge.
        Image(systemName: "chevron.left")
          .font(.lg.weight(.semibold))
          .padding(.leading, WatchTheme.topRowSide)
          .frame(width: WatchTheme.tap, height: WatchTheme.tap, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Back")
      accessory.fixedSize().padding(.leading, -WatchTheme.accessoryPull).allowsHitTesting(false)
      Spacer(minLength: WatchTheme.gap)
      Text(title).font(.base).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityAddTraits(.isHeader)
    }
    .frame(height: WatchTheme.tap)
    .padding(.trailing, WatchTheme.topRowSide)
  }
}

extension View {
  /// The pushed screen under the app's own top row, the system's bar hidden.
  func watchTopBar<A: View>(_ title: String, @ViewBuilder accessory: () -> A) -> some View {
    VStack(spacing: -WatchTheme.topRowTuck) {
      WatchTopBar(title: title, accessory: accessory)
        .padding(.top, WatchTheme.topBarInset)
        // What scrolls up (a too tall set on 40 mm) goes under the row, not
        // through it; the tucked strip at its bottom stays clear.
        .background(alignment: .top) {
          WatchTheme.background.padding(.bottom, WatchTheme.topRowTuck).ignoresSafeArea(edges: .top)
        }
        // In front of the screen below: a set's paged `TabView` reaches up
        // over this row unseen and took every tap on the chevron.
        .zIndex(1)
      self
    }
    // The hidden bar still leaves its band as the top safe area; the row
    // takes that band (the user's 2026-11-25: the title at the very top).
    .ignoresSafeArea(edges: .top)
    .toolbar(.hidden, for: .navigationBar)
  }

  func watchTopBar(_ title: String) -> some View {
    watchTopBar(title) { EmptyView() }
  }
}
