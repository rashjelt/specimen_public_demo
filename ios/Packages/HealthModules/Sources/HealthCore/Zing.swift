import Foundation

/// The burst of dots around a supplement's circle as it's ticked
/// (2026-11-13): where each dot is at a moment of the burst. Two rings of
/// eight leave the circle's edge, slow down, shrink and fade; the outer
/// ring's dots are larger, the inner ring starts a little later.
public enum Zing {
  /// A dot, measured from the circle's centre (points, y down).
  public struct Dot: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let radius: Double
    public let opacity: Double
  }

  /// How long the burst takes.
  public static let seconds = 0.5
  public static let dotsPerRing = 8

  /// How far past the circle's edge the outer ring's centres go. With the
  /// 28 pt circle and strength 1 no dot leaves a 52 pt row (Today's).
  static let outerTravel = 11.0
  static let innerTravel = 6.0
  /// The dots start this far inside the edge, from under the circle.
  static let inset = 2.0
  static let outerRadius = 2.2
  static let innerRadius = 1.3
  /// The inner ring's start, as a share of the burst.
  static let innerDelay = 0.12
  /// The fade starts here (a share of the burst); solid before it.
  static let fadeFrom = 0.55

  /// Settings → Sparkle strength: how far the dots fly, times this; their
  /// size stays (the user's choice 2026-11-18: a larger area, not fatter
  /// dots, flying over the rows around it). 1 is the sparkle as it was made.
  public static let strengths: ClosedRange<Double> = 0.5...3

  private static let step = 2 * Double.pi / Double(dotsPerRing)
  /// The outer ring is turned half a step, so none of its dots goes
  /// straight up or down, where a row has the least room.
  private static let outerTurn = step / 2

  /// The furthest any dot's edge gets from the centre, in any direction.
  public static func extent(circleRadius: Double, strength: Double = 1) -> Double {
    circleRadius + outerTravel * clamped(strength) + outerRadius
  }

  /// The dots at `progress` (0 = the tap, 1 = over). Nothing at 1 or
  /// later, so a circle at rest draws no dots.
  public static func dots(at progress: Double, circleRadius: Double, strength: Double = 1) -> [Dot] {
    guard progress < 1 else { return [] }
    let t = max(0, progress)
    let s = clamped(strength)
    return ring(t, circleRadius, travel: outerTravel * s, size: outerRadius, turn: outerTurn)
      + ring((t - innerDelay) / (1 - innerDelay), circleRadius, travel: innerTravel * s, size: innerRadius, turn: 0)
  }

  static func clamped(_ strength: Double) -> Double {
    min(strengths.upperBound, max(strengths.lowerBound, strength.isFinite ? strength : 1))
  }

  private static func ring(_ t: Double, _ circle: Double, travel: Double, size: Double, turn: Double) -> [Dot] {
    guard t >= 0 else { return [] }
    // Fast out of the circle, slowing to a stop (ease-out cubic).
    let moved = 1 - pow(1 - t, 3)
    let distance = circle - inset + (travel + inset) * moved
    let opacity = t < fadeFrom ? 1 : max(0, 1 - (t - fadeFrom) / (1 - fadeFrom))
    let radius = size * (1 - 0.6 * t)
    return (0..<dotsPerRing).map { k in
      let angle = turn + step * Double(k)
      return Dot(x: distance * sin(angle), y: -distance * cos(angle), radius: radius, opacity: opacity)
    }
  }
}
