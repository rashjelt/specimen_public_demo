import Foundation

/// A card that only peeks over the floating tab bar (Gym's rows under Hard
/// sets per muscle, 2026-11-29): at rest, a few points of its top edge
/// showed above the bar. Measured, not spaced away, so it holds on any
/// phone and with any content above it.
public enum PeekHide {
  /// Under this share of the card above the bar's top edge it counts as
  /// peeking (the user's pick, 2026-11-29: "under half shows").
  public static let peekingBelow = 0.5

  /// The share of a card (0...1) above the bar's top edge. `top` and
  /// `barTop` in the same coordinates, y growing downwards.
  public static func shownShare(top: Double, height: Double, barTop: Double) -> Double {
    guard height > 0 else { return 0 }
    return min(1, max(0, (barTop - top) / height))
  }

  /// What the list last did.
  public enum Mode: Equatable, Sendable {
    /// Still for the wait (and on opening): a peeking card is hidden.
    case rest
    /// Moved down the page, and the wait after: every card shows.
    case shown
    /// Moved back up, and the wait after: a card fades with its place,
    /// as it came in through the bar's fade (the user's find 2026-11-29:
    /// a timed fade at the half "disappears too fast", not like it came).
    case following
  }

  /// A card's opacity (0...1). At rest a card not measured yet (`share`
  /// nil) is hidden, so opening the tab never shows its edge first.
  /// Following: full while the whole card is above the bar's top edge,
  /// gone at `peekingBelow`, on a smoothstep between (soft at both ends).
  public static func opacity(share: Double?, mode: Mode) -> Double {
    switch mode {
    case .shown:
      return 1
    case .rest:
      guard let share else { return 0 }
      return share < peekingBelow ? 0 : 1
    case .following:
      let t = min(1, max(0, ((share ?? 0) - peekingBelow) / (1 - peekingBelow)))
      return t * t * (3 - 2 * t)
    }
  }

  /// Where a list is scrolled to, as its scroll geometry reports it.
  public struct ScrollSpot: Equatable, Sendable {
    public var offset: Double
    public var insetTop: Double
    public var contentHeight: Double
    public init(offset: Double, insetTop: Double, contentHeight: Double) {
      self.offset = offset
      self.insetTop = insetTop
      self.contentHeight = contentHeight
    }
  }

  /// A move the user made: the offset changed with the insets and content
  /// height as they were. Opening a tab also moves the offset (0 → −153 →
  /// −47 on iPhone 13 Pro Max, 2026-11-29) but changes the insets or the
  /// height with it; that must not show the peeking cards. Used because
  /// the List reported no scroll phases (only the first idle).
  public static func isScroll(from old: ScrollSpot, to new: ScrollSpot) -> Bool {
    old.offset != new.offset && old.insetTop == new.insetTop && old.contentHeight == new.contentHeight
  }

  public enum Move: Equatable, Sendable {
    /// Back up the page: `Mode.following`.
    case towardTop
    /// Down the page: `Mode.shown`.
    case towardEnd
  }

  /// The user's move, or nil when it isn't one or is the pull above the
  /// top and its spring back (that would flash the card for the wait).
  public static func move(from old: ScrollSpot, to new: ScrollSpot) -> Move? {
    guard isScroll(from: old, to: new) else { return nil }
    let top = -new.insetTop
    guard old.offset >= top, new.offset >= top else { return nil }
    return new.offset < old.offset ? .towardTop : .towardEnd
  }
}
