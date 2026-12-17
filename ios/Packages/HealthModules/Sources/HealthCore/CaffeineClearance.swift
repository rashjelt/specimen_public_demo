// The caffeine still in the body and when it's mostly cleared (doses /
// leftOf / clearAt), from both logs (Substances.swift reads them).
// Checked by SubstanceFixtureTests.
import Foundation

// MARK: - Caffeine left

public struct CaffeineDose: Sendable, Equatable {
  public let mg: Double
  public let hoursBefore: Double
  public init(mg: Double, hoursBefore: Double) {
    self.mg = mg
    self.hoursBefore = hoursBefore
  }
}

public enum CaffeineClearance {
  /// EFSA's average half-life for healthy adults.
  public static let halfLifeHours = 4.0  // science: decisions.md 2026-11-21
  public static let windowHours = 24.0  // science: decisions.md 2026-11-22
  /// Mostly cleared: what's left at or below this. Only `clearAt`'s default
  /// (tests); the app passes your caffeine-free level from Settings.
  public static let sleepCaffeineMg = 25.0  // science: decisions.md 2026-11-21

  /// Every caffeine dose in the 24 h before `onset`: mg and hours before it.
  public static func doses(_ foods: [FoodLog], _ intake: [IntakeLog], onset: Double) -> [CaffeineDose] {
    var out: [CaffeineDose] = []
    func add(_ at: String, _ mg: Double) {
      guard let t = parseMs(at) else { return }
      if mg > 0 && t <= onset && t >= onset - windowHours * Stats.hourMs {
        out.append(CaffeineDose(mg: mg, hoursBefore: (onset - t) / Stats.hourMs))
      }
    }
    for f in foods { if let at = f.eatenAt { for i in f.items { add(at, Exposures.itemCaffeineMg(i)) } } }
    for e in intake where e.substance == "caffeine" { add(e.takenAt, Intake.amount(e, "caffeine") ?? 0) }
    return out
  }

  public static func leftOf(_ doses: [CaffeineDose], halfLifeH: Double = halfLifeHours) -> Double {
    doses.reduce(0) { $0 + $1.mg * pow(0.5, $1.hoursBefore / halfLifeH) }
  }

  public static func left(_ foods: [FoodLog], _ intake: [IntakeLog], onset: Double, halfLifeH: Double = halfLifeHours) -> Double {
    leftOf(doses(foods, intake, onset: onset), halfLifeH: halfLifeH)
  }

  /// When the caffeine left falls to 25 mg (`belowMg`: Specimen's caffeine-free
  /// level, batch D) (ms); `now` when already low enough; nil with no
  /// caffeine in the last 24 h.
  public static func clearAt(
    _ foods: [FoodLog], _ intake: [IntakeLog], now: Double, halfLifeH: Double = halfLifeHours,
    belowMg: Double = sleepCaffeineMg
  ) -> Double? {
    let times =
      (foods.compactMap { f -> Double? in
        guard let at = f.eatenAt, f.items.contains(where: { Exposures.itemCaffeineMg($0) > 0 }) else { return nil }
        return parseMs(at)
      }
      + intake.compactMap { e -> Double? in
        e.substance == "caffeine" && (Intake.amount(e, "caffeine") ?? 0) > 0 ? parseMs(e.takenAt) : nil
      }).filter { $0 > now - windowHours * Stats.hourMs }
    if times.isEmpty { return nil }
    let from = max(now, times.max()!)
    let l = left(foods, intake, onset: from, halfLifeH: halfLifeH)
    if l <= belowMg { return from }
    return from + log2(l / belowMg) * halfLifeH * Stats.hourMs
  }
}
