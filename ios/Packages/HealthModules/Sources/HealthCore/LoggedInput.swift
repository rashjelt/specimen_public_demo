// Typed values are saved as typed (the user's rule, 2026-11-10; answer 4a of
// docs/audit-save-failures-plan.md): a value out of its range, or with more
// decimals than the limits below allow, is refused with a message, never
// rounded or clamped. The decimal limits come from the server's old columns;
// the phone's own tables have none, so every other amount (food, a drink's
// ml, a weigh-in, height, Every X days, a set's kg) keeps all its decimals.
// HealthData's checks and the forms use the same messages.
import Foundation

public enum LoggedInput {
  /// foods.abv numeric(5,2).
  public static let abvDecimals = 2
  /// intake_products.strength numeric(8,3).
  public static let strengthDecimals = 3
  /// intake_entries.dose and intake_products.default_dose numeric(7,2).
  public static let doseDecimals = 2
  /// A supplement dose's weight (foods.serving numeric(7,2)).
  public static let doseWeightDecimals = 2
  /// intake_products/foods.affects_sleep_hours numeric(4,2), above 0 and at most 24.
  public static let sleepHoursDecimals = 2
  public static let maxSleepHours = 24.0
  /// intake_products/foods.half_life_hours numeric(5,2), above 0 and at most 100.
  public static let halfLifeDecimals = 2
  public static let maxHalfLifeHours = 100.0
  /// intake_products/foods.sleep_effect: null (negative) or this.
  public static let positiveSleepEffect = "positive"
  /// sets.rir check (rir between 0 and 5).
  public static let rir = 0...5

  /// At most `decimals` decimals, allowing for binary floating point (4.75 × 100).
  public static func fits(_ x: Double, decimals: Int) -> Bool {
    let scaled = x * pow(10, Double(decimals))
    return abs(scaled - jsRound(scaled)) < 1e-6
  }

  public static func abvError(_ abv: Double?) -> String? {
    guard let abv, !fits(abv, decimals: abvDecimals) else { return nil }
    return "ABV: at most \(abvDecimals) decimals"
  }

  public static func strengthError(_ strength: Double?) -> String? {
    guard let strength, !fits(strength, decimals: strengthDecimals) else { return nil }
    return "Strength: at most \(strengthDecimals) decimals"
  }

  public static func doseError(_ dose: Double?) -> String? {
    guard let dose, !fits(dose, decimals: doseDecimals) else { return nil }
    return "Dose: at most \(doseDecimals) decimals"
  }

  /// Affects sleep and recovery's hours before sleep.
  public static func sleepHoursError(_ hours: Double?) -> String? {
    guard let hours else { return nil }
    if !(hours > 0 && hours <= maxSleepHours) { return "Hours: more than 0, at most \(jsString(maxSleepHours))" }
    if !fits(hours, decimals: sleepHoursDecimals) { return "Hours: at most \(sleepHoursDecimals) decimals" }
    return nil
  }

  /// A supplement's half-life in hours.
  public static func halfLifeError(_ hours: Double?) -> String? {
    guard let hours else { return nil }
    if !(hours > 0 && hours <= maxHalfLifeHours) { return "Half-life: more than 0, at most \(jsString(maxHalfLifeHours)) h" }
    if !fits(hours, decimals: halfLifeDecimals) { return "Half-life: at most \(halfLifeDecimals) decimals" }
    return nil
  }

  public static func doseWeightError(_ grams: Double?) -> String? {
    guard let grams, !fits(grams, decimals: doseWeightDecimals) else { return nil }
    return "One dose: at most \(doseWeightDecimals) decimals"
  }

  public static func rirError(_ rir: Int?) -> String? {
    guard let rir, !self.rir.contains(rir) else { return nil }
    return "RIR must be between \(self.rir.lowerBound) and \(self.rir.upperBound)"
  }

  /// A strength as its field shows it: up to 3 decimals, so a saved 0.125
  /// reads back as typed.
  public static func strengthText(_ strength: Double) -> String {
    Format.fmt(jsRound(strength * 1000) / 1000, min: 0, max: strengthDecimals)
  }
}
