import HealthCore
import SwiftUI

extension EnvironmentValues {
  /// The floating tab bar's top edge in global coordinates (`TabScreen`).
  @Entry var tabBarTop: CGFloat = .infinity
  /// What the tab's list last did (`TabScreen.hidesPeeking`); a tab that
  /// doesn't hide peeking cards stays `.shown`.
  @Entry var peekMode = PeekHide.Mode.shown
}

extension View {
  /// On a card's row: the card fades while it only peeks over the tab bar
  /// (`PeekHide`; Gym, 2026-11-29). Its white is the row background, so
  /// the background fades with the content.
  func peekHidden() -> some View {
    modifier(PeekHidden())
  }

  /// On a tab's list: sets `peekMode` from its scrolling (`on`: the tab
  /// hides peeking cards). A modifier of its own, so a scroll frame
  /// redraws only it, not the tab's content (the reviewer's find,
  /// 2026-11-29).
  func peekQuietWatch(on: Bool) -> some View {
    modifier(PeekQuietWatch(on: on))
  }
}

private struct PeekQuietWatch: ViewModifier {
  let on: Bool
  /// At rest on opening, so a peeking card never shows first.
  @State private var mode = PeekHide.Mode.rest
  /// The wait after the latest move; each move restarts it.
  @State private var wait: Task<Void, Never>?

  func body(content: Content) -> some View {
    content
      // Down the page every card shows; back up each fades with its place.
      // Either way the page goes back to rest after `Motion.peekQuiet`
      // still. `onScrollPhaseChange` reported only the first idle here.
      .onScrollGeometryChange(for: PeekHide.ScrollSpot.self) { g in
        PeekHide.ScrollSpot(
          offset: g.contentOffset.y, insetTop: g.contentInsets.top, contentHeight: g.contentSize.height)
      } action: { old, new in
        guard on, let move = PeekHide.move(from: old, to: new) else { return }
        let next: PeekHide.Mode = move == .towardTop ? .following : .shown
        if mode != next { withAnimation(Motion.peekFade) { mode = next } }
        wait?.cancel()
        wait = Task {
          do { try await Task.sleep(for: Motion.peekQuiet) } catch { return }
          withAnimation(Motion.peekFade) { mode = .rest }
        }
      }
      .onDisappear { wait?.cancel() }
      .environment(\.peekMode, on ? mode : .shown)
  }
}

private struct PeekHidden: ViewModifier {
  @Environment(\.peekMode) private var mode
  @Environment(\.tabBarTop) private var barTop
  /// The card's share above the bar; nil until first measured.
  @State private var share: Double?

  func body(content: Content) -> some View {
    let opacity = PeekHide.opacity(share: share, mode: mode)
    content
      .opacity(opacity)
      .allowsHitTesting(opacity > 0)
      .accessibilityHidden(opacity == 0)
      // The background is the whole card (the content sits inside its
      // padding), so it is what's measured.
      .listRowBackground(
        Theme.surface
          .opacity(opacity)
          .onGeometryChange(for: Double.self) { g in
            let f = g.frame(in: .global)
            return PeekHide.shownShare(top: f.minY, height: f.height, barTop: barTop)
          } action: { new in
            // Following the finger: each frame as it is. The first
            // measurement sets the card as it opens, unfaded; at rest a
            // change (the content above it changed height) fades.
            if share == nil || mode == .following
              || PeekHide.opacity(share: new, mode: mode) == PeekHide.opacity(share: share, mode: mode)
            {
              share = new
            } else {
              withAnimation(Motion.peekFade) { share = new }
            }
          }
      )
  }
}
