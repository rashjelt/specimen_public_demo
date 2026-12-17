// A caffeine drink's tile on Substances (UI critique plan step 4,
// 2026-11-28): "106 mg, 330 ml, 139 kcal", for the serving a tap logs.
import Foundation

public enum DrinkTile {
  public struct Values: Sendable, Equatable {
    public let ml: Double
    public let kcal: Double
    /// nil when the label has no caffeine.
    public let caffeineMg: Double?
  }

  /// The serving falls back as `logExact` does (SubstanceWrites.swift), so
  /// the tile shows what a tap saves.
  public static func values(kcal100: Double, micros: [Micro], serving: Double?, defaultGrams: Double?) -> Values {
    let ml = serving ?? defaultGrams ?? 100
    let item = FoodLog.Item(grams: ml, unit: "ml", abv: nil, serving: serving, micros: micros)
    let mg = Micros.amount(micros, "caffeine") == nil ? nil : Exposures.itemCaffeineMg(item)
    return Values(ml: ml, kcal: ml * kcal100 / 100, caffeineMg: mg)
  }

  /// Leads with the mg when the label has caffeine (the user's call
  /// 2026-12-15): "160 mg, 500 ml, 235 kcal".
  public static func text(_ v: Values) -> String {
    (v.caffeineMg.map { "\(Format.metric($0)) mg, " } ?? "") + "\(Format.metric(v.ml)) ml, \(Format.metric(v.kcal)) kcal"
  }

  public static func text(kcal100: Double, micros: [Micro], serving: Double?, defaultGrams: Double?) -> String {
    text(values(kcal100: kcal100, micros: micros, serving: serving, defaultGrams: defaultGrams))
  }
}
