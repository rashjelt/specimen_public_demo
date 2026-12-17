import HealthCore
import Testing

/// Expected values by hand (decisions.md 2026-11-29): a 48 pt card, the
/// bar's top at 843 pt.
@Suite struct PeekHideTests {
  @Test func underHalfShownHides() {
    let share = PeekHide.shownShare(top: 820, height: 48, barTop: 843)  // 23 / 48
    #expect(abs(share - 0.479) < 0.001)
    #expect(PeekHide.opacity(share: share, mode: .rest) == 0)
  }

  @Test func overHalfShownStays() {
    let share = PeekHide.shownShare(top: 818, height: 48, barTop: 843)  // 25 / 48
    #expect(abs(share - 0.521) < 0.001)
    #expect(PeekHide.opacity(share: share, mode: .rest) == 1)
  }

  @Test func underTheBarHidesAndAboveItStays() {
    #expect(PeekHide.shownShare(top: 850, height: 48, barTop: 843) == 0)
    #expect(PeekHide.opacity(share: 0, mode: .rest) == 0)
    #expect(PeekHide.shownShare(top: 700, height: 48, barTop: 843) == 1)
    #expect(PeekHide.opacity(share: 1, mode: .rest) == 1)
  }

  @Test func everyCardShowsAfterAMoveDown() {
    #expect(PeekHide.opacity(share: 0.1, mode: .shown) == 1)
    #expect(PeekHide.opacity(share: nil, mode: .shown) == 1)
  }

  @Test func notMeasuredYetHidesAtRest() {
    #expect(PeekHide.opacity(share: nil, mode: .rest) == 0)
  }

  /// Smoothstep by hand: t = (share − 0.5) / 0.5, t²(3 − 2t).
  @Test func movingUpTheCardFadesWithItsPlace() {
    #expect(PeekHide.opacity(share: 1, mode: .following) == 1)
    #expect(PeekHide.opacity(share: 0.875, mode: .following) == 0.84375)  // t 0.75
    #expect(PeekHide.opacity(share: 0.75, mode: .following) == 0.5)  // t 0.5
    #expect(PeekHide.opacity(share: 0.625, mode: .following) == 0.15625)  // t 0.25
    #expect(PeekHide.opacity(share: 0.5, mode: .following) == 0)
    #expect(PeekHide.opacity(share: 0.12, mode: .following) == 0)
  }

  /// The values logged opening Gym on iPhone 13 Pro Max (2026-11-29).
  @Test func openingTheTabIsNotAScroll() {
    typealias Spot = PeekHide.ScrollSpot
    #expect(!PeekHide.isScroll(from: Spot(offset: 0, insetTop: 0, contentHeight: 0), to: Spot(offset: -153, insetTop: 153, contentHeight: 0)))
    #expect(!PeekHide.isScroll(from: Spot(offset: -153, insetTop: 153, contentHeight: 0), to: Spot(offset: -47, insetTop: 47, contentHeight: 93)))
    #expect(!PeekHide.isScroll(from: Spot(offset: -47, insetTop: 47, contentHeight: 93), to: Spot(offset: -47, insetTop: 47, contentHeight: 928.7)))
  }

  @Test func aMoveOfTheOffsetAloneIsAScroll() {
    typealias Spot = PeekHide.ScrollSpot
    #expect(PeekHide.isScroll(from: Spot(offset: -47, insetTop: 47, contentHeight: 928.7), to: Spot(offset: -37, insetTop: 47, contentHeight: 928.7)))
  }

  /// At the top the offset is −47 (the inset); down the page it grows.
  @Test func theMovesDirection() {
    func spot(_ offset: Double) -> PeekHide.ScrollSpot { .init(offset: offset, insetTop: 47, contentHeight: 928.7) }
    #expect(PeekHide.move(from: spot(-47), to: spot(-37)) == .towardEnd)
    #expect(PeekHide.move(from: spot(33), to: spot(23)) == .towardTop)
    #expect(PeekHide.move(from: spot(-37), to: spot(-47)) == .towardTop)
  }

  @Test func thePullAboveTheTopAndItsSpringBackAreNoMove() {
    func spot(_ offset: Double) -> PeekHide.ScrollSpot { .init(offset: offset, insetTop: 47, contentHeight: 928.7) }
    #expect(PeekHide.move(from: spot(-47), to: spot(-57)) == nil)
    #expect(PeekHide.move(from: spot(-100), to: spot(-60)) == nil)
    #expect(PeekHide.move(from: spot(-48), to: spot(-47)) == nil)
    #expect(PeekHide.move(from: spot(0), to: spot(-153)) == nil)
  }
}
