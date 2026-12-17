// A form screen's main action at the bottom right, in thumb reach (the
// user's ask, 2026-11-11), the same on every form. (The row swipe to
// delete that lived here went 2026-11-11: it caught the sheet's pull down.)
import SwiftUI

extension View {
  /// The screen's main action (Log, Save) floating at the bottom right:
  /// glass in the accent. `leading` sits on
  /// its left in the same bar (a meal's time).
  /// `shown` false: no bar at all (a new meal before its first ingredient:
  /// a faint Log there read as clutter, 2026-11-11).
  func thumbAction<Leading: View>(
    _ label: String, disabled: Bool = false, shown: Bool = true, action: @escaping () -> Void,
    @ViewBuilder leading: () -> Leading
  ) -> some View {
    modifier(ThumbBar(label: label, disabled: disabled, shown: shown, action: action, leading: leading()))
  }

  func thumbAction(_ label: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
    thumbAction(label, disabled: disabled, action: action) { EmptyView() }
  }

  /// A capsule of glass around a small control that floats over the content.
  func glassCapsule() -> some View {
    glassEffect(.regular.interactive(), in: Capsule())
  }
}

private struct ThumbBar<Leading: View>: ViewModifier {
  let label: String
  let disabled: Bool
  let shown: Bool
  let action: () -> Void
  let leading: Leading
  @Environment(\.accent) private var accent

  func body(content: Content) -> some View {
    content.safeAreaInset(edge: .bottom, spacing: 0) {
      if shown {
        HStack(spacing: 12) {
          leading.fixedSize()
          Spacer(minLength: 0)
          button
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .padding(.top, 4)
      }
    }
  }

  @Environment(\.onAccent) private var onAccent

  @ViewBuilder private var button: some View {
    let label = Text(label).font(.lg.weight(.semibold)).foregroundStyle(onAccent).lineLimit(1)
      .padding(.horizontal, 26).frame(minHeight: 52)
    // The accent under interactive glass: orange wherever it renders (the
    // Mac render host drops .glassProminent's tint), glass edge and press.
    Button(action: action) { label.background(accent, in: Capsule()).glassEffect(.regular.interactive(), in: Capsule()) }
      .buttonStyle(.plain)
      .opacity(disabled ? 0.4 : 1)
      .disabled(disabled)
  }
}
