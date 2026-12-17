// Insights (step 7a): protein feedings, Pearson r, Nordic Nutrition Recommendations 2023 reference values and EFSA
// tolerable upper intake levels. The fiber and micronutrient gaps are in
// NutrientGaps.swift, sleep regularity in SleepRegularity.swift.
// Checked by InsightsFixtureTests.
import Foundation

// MARK: - Targets and protein

public enum Insights {
  /// Meals within this many minutes of the previous one are one feeding (batch D).
  public static let feedingGapMin = 60.0  // science: decisions.md 2026-11-22
  /// Protein per meal's food days, today included.
  public static let proteinDays = 14  // science: decisions.md 2026-12-08

  public struct Feeding: Sendable, Equatable {
    /// Indices into the meals given, in time order.
    public let meals: [Int]
    public let protein: Double
    /// Together they reach the threshold: every meal in it gets ✓P.
    public let met: Bool
  }

  /// A day's meals as feedings: sorted by time,
  /// a meal within 60 min of the previous one joins its feeding (a chain); a
  /// meal without a time is a feeding of its own.
  public static func proteinFeedings(
    _ meals: [(atMs: Double?, protein: Double)], thresholdG: Double
  ) -> (feedings: [Feeding], adequate: Int, count: Int) {
    let timed = meals.indices.filter { meals[$0].atMs != nil }.sorted {
      let a = meals[$0].atMs!, b = meals[$1].atMs!
      return a != b ? a < b : $0 < $1
    }
    var groups: [[Int]] = []
    var lastMs: Double?
    for i in timed {
      let at = meals[i].atMs!
      if let lastMs, at - lastMs <= feedingGapMin * 60_000 { groups[groups.count - 1].append(i) } else { groups.append([i]) }
      lastMs = at
    }
    for i in meals.indices where meals[i].atMs == nil { groups.append([i]) }
    let feedings = groups.map { g in
      let protein = g.reduce(0.0) { $0 + meals[$1].protein }
      return Feeding(meals: g, protein: protein, met: protein >= thresholdG)
    }
    return (feedings, feedings.filter(\.met).count, feedings.count)
  }

  /// The meals of `meals` that get ✓P: each meal of a feeding reaching `thresholdG`.
  public static func proteinMet(_ meals: [(atMs: Double?, protein: Double)], thresholdG: Double) -> Set<Int> {
    Set(proteinFeedings(meals, thresholdG: thresholdG).feedings.filter(\.met).flatMap(\.meals))
  }

  /// Pearson correlation; nil below 3 pairs or without variance.
  public static func pearson(_ xs: [Double], _ ys: [Double]) -> Double? {
    let n = min(xs.count, ys.count)
    guard n >= 3 else { return nil }
    let mx = Stats.sum(Array(xs.prefix(n))) / Double(n)
    let my = Stats.sum(Array(ys.prefix(n))) / Double(n)
    var sxy = 0.0
    var sxx = 0.0
    var syy = 0.0
    for i in 0..<n {
      let dx = xs[i] - mx
      let dy = ys[i] - my
      sxy += dx * dy
      sxx += dx * dx
      syy += dy * dy
    }
    return sxx == 0 || syy == 0 ? nil : sxy / (sxx * syy).squareRoot()
  }
}

// MARK: - Nordic Nutrition Recommendations

public enum AgeGroup: String, Sendable, Codable {
  case a18_24 = "18–24"
  case a25_50 = "25–50"
  case a51_70 = "51–70"
  case over70 = "> 70"
}

public struct NnrValue: Sendable, Equatable {
  public enum Kind: String, Sendable, Codable {
    case ri = "RI"
    case ai = "AI"
    case limit = "limit"
  }
  public let key: String
  public let name: String
  public let unit: String
  public let kind: Kind
  public let amount: Double
  public let perMJ: Bool
  public let note: String?

  public init(key: String, name: String, unit: String, kind: Kind, amount: Double, perMJ: Bool = false, note: String? = nil) {
    self.key = key
    self.name = name
    self.unit = unit
    self.kind = kind
    self.amount = amount
    self.perMJ = perMJ
    self.note = note
  }
}

public struct UpperLevel: Sendable, Equatable {
  public enum Scope: String, Sendable, Codable {
    case all
    case supplements
  }
  public let key: String
  public let amount: Double
  public let unit: String
  public let scope: Scope

  public init(key: String, amount: Double, unit: String, scope: Scope) {
    self.key = key
    self.amount = amount
    self.unit = unit
    self.scope = scope
  }
}

public enum Nnr {
  /// NNR's adult values start at this age; younger, the app compares nothing.
  public static let adultAge = 18  // science: decisions.md 2026-11-22

  public static func ageGroup(_ age: Int) -> AgeGroup? {
    if age < adultAge { return nil }
    if age <= 24 { return .a18_24 }  // science: decisions.md 2026-11-22
    if age <= 50 { return .a25_50 }  // science: decisions.md 2026-11-22
    if age <= 70 { return .a51_70 }  // science: decisions.md 2026-11-22
    return .over70
  }

  private struct Row {
    let key, name, unit: String
    let kind: NnrValue.Kind
    /// [18–24, 25–50, 51–70, > 70] × (female, male).
    let v: [(Double, Double)]
  }

  private static let notes: [String: String] = [
    "vitamin_d": "NNR: 20 µg/day with little or no sun exposure.",  // science: decisions.md 2026-11-22
    // Iron: women 51+ only (men none); women under 51 get `ironMenstruatingNote`.
    "iron": "Assumes no menstruation at 51+; if menstruating, NNR uses 15 mg.",  // science: decisions.md 2026-11-22
    "zinc": "Assumes a mixed diet with ~600 mg/day phytate.",  // science: decisions.md 2026-11-22
    "niacin": "NNR counts niacin equivalents (including tryptophan); labels list niacin only, so this reads low.",
  ]

  /// Iron for women under 51, whose 15 mg assumes menstruation.
  static let ironMenstruatingNote = "NNR sets 15 mg if menstruating, and 8 mg after menopause."  // science: decisions.md 2026-11-23

  /// A row's note; iron's by sex and age group.
  static func note(_ key: String, sex: Sex, group: Int) -> String? {
    guard key == "iron" else { return notes[key] }
    if sex == .male { return nil }
    return group < 2 ? ironMenstruatingNote : notes[key]
  }

  private static let table: [Row] = [  // science: decisions.md 2026-11-22
    Row(key: "vitamin_a", name: "Vitamin A", unit: "µg", kind: .ri, v: [(700, 800), (700, 800), (700, 800), (650, 750)]),  // science: decisions.md 2026-11-22
    Row(key: "vitamin_e", name: "Vitamin E", unit: "mg", kind: .ai, v: [(10, 11), (10, 11), (9, 11), (9, 11)]),  // science: decisions.md 2026-11-22
    Row(key: "vitamin_k", name: "Vitamin K", unit: "µg", kind: .ai, v: [(65, 75), (65, 75), (60, 70), (60, 70)]),  // science: decisions.md 2026-11-22
    Row(key: "vitamin_c", name: "Vitamin C", unit: "mg", kind: .ri, v: [(95, 110), (95, 110), (95, 110), (95, 110)]),  // science: decisions.md 2026-11-22
    Row(key: "riboflavin", name: "Riboflavin (B2)", unit: "mg", kind: .ri, v: [(1.6, 1.6), (1.6, 1.6), (1.6, 1.6), (1.6, 1.6)]),  // science: decisions.md 2026-11-22
    Row(key: "pantothenic_acid", name: "Pantothenic acid (B5)", unit: "mg", kind: .ai, v: [(5, 5), (5, 5), (5, 5), (5, 5)]),  // science: decisions.md 2026-11-22
    Row(key: "vitamin_b6", name: "Vitamin B6", unit: "mg", kind: .ri, v: [(1.6, 1.8), (1.6, 1.8), (1.6, 1.8), (1.6, 1.7)]),  // science: decisions.md 2026-11-22
    Row(key: "biotin", name: "Biotin (B7)", unit: "µg", kind: .ai, v: [(40, 40), (40, 40), (40, 40), (40, 40)]),  // science: decisions.md 2026-11-22
    Row(key: "folate", name: "Folate (B9)", unit: "µg", kind: .ri, v: [(330, 330), (330, 330), (330, 330), (330, 330)]),  // science: decisions.md 2026-11-22
    Row(key: "vitamin_b12", name: "Vitamin B12", unit: "µg", kind: .ai, v: [(4, 4), (4, 4), (4, 4), (4, 4)]),  // science: decisions.md 2026-11-22
    Row(key: "calcium", name: "Calcium", unit: "mg", kind: .ri, v: [(1000, 1000), (950, 950), (950, 950), (950, 950)]),  // science: decisions.md 2026-11-22
    Row(key: "iron", name: "Iron", unit: "mg", kind: .ri, v: [(15, 9), (15, 9), (8, 9), (7, 9)]),  // science: decisions.md 2026-11-22
    Row(key: "zinc", name: "Zinc", unit: "mg", kind: .ri, v: [(9.7, 12.7), (9.7, 12.7), (9.5, 12.4), (9.3, 12.1)]),  // science: decisions.md 2026-11-22
    Row(key: "copper", name: "Copper", unit: "mg", kind: .ri, v: [(0.9, 0.9), (0.9, 0.9), (0.9, 0.9), (0.9, 0.9)]),  // science: decisions.md 2026-11-22
    Row(key: "phosphorus", name: "Phosphorus", unit: "mg", kind: .ai, v: [(550, 550), (520, 520), (520, 520), (520, 520)]),  // science: decisions.md 2026-11-22
    Row(key: "potassium", name: "Potassium", unit: "mg", kind: .ai, v: [(3500, 3500), (3500, 3500), (3500, 3500), (3500, 3500)]),  // science: decisions.md 2026-11-22
    Row(key: "magnesium", name: "Magnesium", unit: "mg", kind: .ai, v: [(300, 350), (300, 350), (300, 350), (300, 350)]),  // science: decisions.md 2026-11-22
    Row(key: "iodine", name: "Iodine", unit: "µg", kind: .ai, v: [(150, 150), (150, 150), (150, 150), (150, 150)]),  // science: decisions.md 2026-11-22
    Row(key: "selenium", name: "Selenium", unit: "µg", kind: .ai, v: [(75, 90), (75, 90), (75, 90), (75, 85)]),  // science: decisions.md 2026-11-22
    Row(key: "fluoride", name: "Fluoride", unit: "mg", kind: .ai, v: [(3.2, 3.8), (3.2, 3.7), (3.1, 3.7), (3.0, 3.5)]),  // science: decisions.md 2026-11-22
    Row(key: "manganese", name: "Manganese", unit: "mg", kind: .ai, v: [(3, 3), (3, 3), (3, 3), (3, 3)]),  // science: decisions.md 2026-11-22
    Row(key: "molybdenum", name: "Molybdenum", unit: "µg", kind: .ai, v: [(65, 65), (65, 65), (65, 65), (65, 65)]),  // science: decisions.md 2026-11-22
  ]

  public static let upperLevelsList: [UpperLevel] = [  // science: decisions.md 2026-11-22
    UpperLevel(key: "vitamin_d", amount: 100, unit: "µg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "calcium", amount: 2500, unit: "mg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "zinc", amount: 25, unit: "mg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "selenium", amount: 255, unit: "µg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "iodine", amount: 600, unit: "µg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "copper", amount: 5, unit: "mg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "molybdenum", amount: 600, unit: "µg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "vitamin_b6", amount: 12, unit: "mg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "vitamin_e", amount: 300, unit: "mg", scope: .all),  // science: decisions.md 2026-11-22
    UpperLevel(key: "magnesium", amount: 250, unit: "mg", scope: .supplements),  // science: decisions.md 2026-11-22
    UpperLevel(key: "folate", amount: 1000, unit: "µg", scope: .supplements),  // science: decisions.md 2026-11-22
    UpperLevel(key: "vitamin_a", amount: 3000, unit: "µg", scope: .supplements),  // science: decisions.md 2026-11-22
  ]

  /// Reference values for one adult, or nil under 18.
  public static func values(sex: Sex, age: Int) -> [NnrValue]? {
    guard let g = ageGroup(age) else { return nil }
    let gi: Int =
      switch g {
      case .a18_24: 0
      case .a25_50: 1
      case .a51_70: 2
      case .over70: 3
      }
    var out: [NnrValue] = [
      NnrValue(key: "fiber", name: "Fiber", unit: "g", kind: .ri, amount: 3, perMJ: true),  // science: decisions.md 2026-11-22
      NnrValue(key: "vitamin_d", name: "Vitamin D", unit: "µg", kind: .ri, amount: age >= 75 ? 20 : 10, note: notes["vitamin_d"]),  // science: decisions.md 2026-11-22
      NnrValue(key: "thiamin", name: "Thiamin (B1)", unit: "mg", kind: .ri, amount: 0.1, perMJ: true),  // science: decisions.md 2026-11-22
      NnrValue(key: "niacin", name: "Niacin (B3)", unit: "mg", kind: .ri, amount: 1.6, perMJ: true, note: notes["niacin"]),  // science: decisions.md 2026-11-22
    ]
    for r in table {
      let pair = r.v[gi]
      out.append(
        NnrValue(
          key: r.key, name: r.name, unit: r.unit, kind: r.kind, amount: sex.pick(female: pair.0, male: pair.1),
          note: note(r.key, sex: sex, group: gi)))
    }
    out.append(
      NnrValue(
        key: "sodium", name: "Sodium", unit: "mg", kind: .limit, amount: sodiumLimitMg,
        note: "Limit, not a target. From sodium, or salt ÷ \(Format.num(Micros.saltPerSodium, 1))."))
    return out
  }

  /// WHO 2012's < 2 g and EFSA 2019's 2.0 g, not NNR 2023's 2.3 g (Table 16).
  public static let sodiumLimitMg = 2000.0  // science: decisions.md 2026-12-07

  /// NNR 2023 Box 6: at least 3 g/MJ, about 25 g a day for women and 35 g
  /// for men at the reference energy intakes.
  public static let fibreAimG = (female: 25.0, male: 35.0)  // science: decisions.md 2026-12-07

  /// Food's week: your sex's fibre aim, both with none chosen or neither
  /// (no NNR value for intersex or unspecified, so no midpoint is made up).
  public static func fibreAimText(_ sex: Sex?) -> String {
    switch sex {
    case .female: "aim ≥ \(Format.metric(fibreAimG.female)) g"
    case .male: "aim ≥ \(Format.metric(fibreAimG.male)) g"
    case .intersex, .unspecified, nil: "aim ≥ \(Format.metric(fibreAimG.female))–\(Format.metric(fibreAimG.male)) g"
    }
  }

  public static func upperLevels(age: Int) -> [UpperLevel]? {
    age >= adultAge ? upperLevelsList : nil
  }
}
