import Foundation
import Testing

@testable import HealthCore

/// The tick's burst of dots (2026-11-13): what the eye can't judge on the
/// phone, that nothing is left drawn after it and that no dot leaves the row.
@Suite struct ZingTests {
  private let circle = 14.0

  @Test func nothingIsDrawnOnceTheBurstIsOver() {
    #expect(Zing.dots(at: 1, circleRadius: circle).isEmpty)
    #expect(Zing.dots(at: 1.5, circleRadius: circle).isEmpty)
    // The last frames are all but gone, so the end isn't a jump.
    #expect(Zing.dots(at: 0.99, circleRadius: circle).allSatisfy { $0.opacity < 0.05 })
  }

  @Test func theBurstStartsAtTheCirclesEdge() {
    let dots = Zing.dots(at: 0, circleRadius: circle)
    // Only the outer ring at the tap; the inner one follows.
    #expect(dots.count == Zing.dotsPerRing)
    for d in dots {
      #expect(abs((d.x * d.x + d.y * d.y).squareRoot() - (circle - Zing.inset)) < 1e-9)
      #expect(d.opacity == 1)
    }
    #expect(Zing.dots(at: -1, circleRadius: circle) == dots)
    #expect(Zing.dots(at: 0.5, circleRadius: circle).count == 2 * Zing.dotsPerRing)
  }

  @Test func noDotLeavesARowOfToday() {
    // Today's supplement row: the 28 pt circle and 12 pt above and below.
    let halfRow = 26.0
    let extent = Zing.extent(circleRadius: circle)
    for step in 0...200 {
      for d in Zing.dots(at: Double(step) / 200, circleRadius: circle) {
        #expect(abs(d.y) + d.radius < halfRow)
        #expect((d.x * d.x + d.y * d.y).squareRoot() + d.radius < extent + 1e-9)
      }
    }
  }

  @Test func everyStrengthStaysInsideItsDrawingArea() {
    // The canvas is 2 × extent wide and high: a dot past it would be cut.
    for strength in stride(from: Zing.strengths.lowerBound, through: Zing.strengths.upperBound, by: 0.05) {
      let extent = Zing.extent(circleRadius: circle, strength: strength)
      for step in 0...100 {
        for d in Zing.dots(at: Double(step) / 100, circleRadius: circle, strength: strength) {
          #expect((d.x * d.x + d.y * d.y).squareRoot() + d.radius < extent + 1e-9)
        }
      }
    }
  }

  @Test func strengthSpreadsTheDotsWithoutMakingThemBigger() {
    #expect(Zing.dots(at: 0.4, circleRadius: circle, strength: 1) == Zing.dots(at: 0.4, circleRadius: circle))
    func reach(_ s: Double) -> Double {
      Zing.dots(at: 0.9, circleRadius: circle, strength: s).map { ($0.x * $0.x + $0.y * $0.y).squareRoot() }.max() ?? 0
    }
    #expect(reach(0.5) < reach(1))
    #expect(reach(1) < reach(3))
    // Up and down as far as sideways: no flattening.
    let strong = Zing.dots(at: 0.9, circleRadius: circle, strength: 3)
    #expect(abs((strong.map { abs($0.y) }.max() ?? 0) - (strong.map { abs($0.x) }.max() ?? 0)) < 1e-9)
    // The same dot sizes at every strength.
    for p in [0.0, 0.3, 0.7] {
      #expect(
        Zing.dots(at: p, circleRadius: circle, strength: 3).map(\.radius)
          == Zing.dots(at: p, circleRadius: circle, strength: 0.5).map(\.radius))
    }
    // Out of range or not a number: the nearest end, or 1.
    #expect(Zing.dots(at: 0.4, circleRadius: circle, strength: 9) == Zing.dots(at: 0.4, circleRadius: circle, strength: 3))
    #expect(Zing.dots(at: 0.4, circleRadius: circle, strength: .nan) == Zing.dots(at: 0.4, circleRadius: circle))
  }

  @Test func theDotsOnlyMoveOutwardAndFade() {
    var last = (distance: 0.0, opacity: 1.0)
    for step in 0...100 {
      guard let d = Zing.dots(at: Double(step) / 100, circleRadius: circle).first else { continue }
      let distance = (d.x * d.x + d.y * d.y).squareRoot()
      #expect(distance >= last.distance)
      #expect(d.opacity <= last.opacity)
      last = (distance, d.opacity)
    }
  }
}
