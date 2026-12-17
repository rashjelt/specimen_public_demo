// The estimated blood alcohol (Widmark): the night summary's BAC at sleep
// onset (analysis only) and, in AlcoholSleep.swift, the curve over sleep.
// Moved out of NightSummary.swift (2026-12-08) to keep it under 400 lines.
import Foundation

public enum Bac {
  /// Distribution factor r without a height, by biological sex assigned at
  /// birth (Widmark 1932); intersex or unspecified: the midpoint, 0.615.
  public static let rFemale = 0.55  // science: decisions.md 2026-11-21
  public static let rMale = 0.68  // science: decisions.md 2026-11-21
  /// With a height, Forrest's r from BMI (Searle 2015 Table 2; Maskell 2019:
  /// the best fit for women): intercept − perBmi × BMI. No BMI limit
  /// (docs/assumed.md).
  public static let forrestFemale = (intercept: 0.9367, perBmi: 0.01240)  // science: decisions.md 2026-12-06
  public static let forrestMale = (intercept: 1.0181, perBmi: 0.01213)  // science: decisions.md 2026-12-06

  /// r for this body, worked out on read: Forrest's with a height and a
  /// weight, else Widmark's; intersex or unspecified the midpoint either way.
  public static func r(_ body: Body) -> Double {
    guard let cm = body.heightCm, cm > 0, body.weightKg > 0 else { return body.sex.pick(female: rFemale, male: rMale) }
    let bmi = body.weightKg / ((cm / 100) * (cm / 100))
    return body.sex.pick(
      female: forrestFemale.intercept - forrestFemale.perBmi * bmi, male: forrestMale.intercept - forrestMale.perBmi * bmi)
  }
  /// Elimination, ‰ per hour (1b, 2026-11-21: 0.15 for the BAC row and the
  /// alcohol during sleep alike; people clear 0.10–0.35).
  public static let eliminationPerHour = 0.15  // science: decisions.md 2026-11-21
  /// Each drink is taken up evenly over this long.
  public static let absorbMin = 45.0  // science: decisions.md 2026-11-22
  public static let stepMin = 5.0

  public struct Drink: Sendable, Equatable {
    public let at: Double
    public let grams: Double
    public init(at: Double, grams: Double) {
      self.at = at
      self.grams = grams
    }
  }

  public struct Body: Sendable, Equatable {
    public let sex: Sex
    public let weightKg: Double
    /// Your height as entered in Settings; nil when not set.
    public let heightCm: Double?
    public init(sex: Sex, weightKg: Double, heightCm: Double? = nil) {
      self.sex = sex
      self.weightKg = weightKg
      self.heightCm = heightCm
    }
  }

  /// BAC in ‰ at `at`, or nil without drinks before it or a usable weight.
  /// `absorbMinutes` other than `absorbMin` only for the web fixture (30).
  public static func at(
    _ drinks: [Drink], _ at: Double, body: Body, eliminationPerHour k: Double = eliminationPerHour,
    absorbMinutes: Double = absorbMin
  ) -> Double? {
    let list = drinks.filter { $0.grams > 0 && $0.at < at }
    guard !list.isEmpty, body.weightKg > 0 else { return nil }
    let volume = r(body) * body.weightKg
    let absorb = absorbMinutes * Stats.minuteMs
    let step = stepMin * Stats.minuteMs
    var bac = 0.0
    var t = list.map(\.at).min()!
    while t < at {
      let end = min(at, t + step)
      var grams = 0.0
      for d in list {
        let overlap = min(end, d.at + absorb) - max(t, d.at)
        if overlap > 0 { grams += (d.grams * overlap) / absorb }
      }
      bac = max(0, bac + grams / volume - (k * (end - t)) / (60 * Stats.minuteMs))
      t += step
    }
    return bac
  }
}
