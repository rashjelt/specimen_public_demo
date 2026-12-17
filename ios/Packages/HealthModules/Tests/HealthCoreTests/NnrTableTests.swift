import Foundation
import HealthCore
import Testing

// The reference values typed from the published tables, row by row as
// printed, not from the code: NNR 2023 (nord2023-003, the PDF updated 7.3.2025)
// Tables 12–15 pp. 69–72 and Box 6 p. 65, and EFSA's overview of upper
// levels (v11, August 2025) Tables 1 and 3, adults. A slip typing either
// side fails here. Sodium's limit is 2000 mg, WHO's and EFSA's (the user's
// pick, 2026-12-07), not NNR's 2.3 g of Table 16.
@Suite struct NnrTableTests {
  /// Ages that land in each printed row: 18–24, 25–50, 51–70, > 70, and 80
  /// for Table 12's footnote 8 (vitamin D 20 µg "for age group 75 years and
  /// older"; under 75 the > 70 row's D is 10).
  static let ages = [20, 30, 60, 72, 80]

  /// Table 12, RI for vitamins: A (µg RE), D (µg), thiamin (mg/MJ),
  /// riboflavin (mg), niacin (NE/MJ), B6 (mg), folate (µg), C (mg).
  static let t12Keys = ["vitamin_a", "vitamin_d", "thiamin", "riboflavin", "niacin", "vitamin_b6", "folate", "vitamin_c"]
  static let t12Female: [[Double]] = [
    [700, 10, 0.1, 1.6, 1.6, 1.6, 330, 95],
    [700, 10, 0.1, 1.6, 1.6, 1.6, 330, 95],
    [700, 10, 0.1, 1.6, 1.6, 1.6, 330, 95],
    [650, 10, 0.1, 1.6, 1.6, 1.6, 330, 95],
    [650, 20, 0.1, 1.6, 1.6, 1.6, 330, 95],
  ]
  static let t12Male: [[Double]] = [
    [800, 10, 0.1, 1.6, 1.6, 1.8, 330, 110],
    [800, 10, 0.1, 1.6, 1.6, 1.8, 330, 110],
    [800, 10, 0.1, 1.6, 1.6, 1.8, 330, 110],
    [750, 10, 0.1, 1.6, 1.6, 1.7, 330, 110],
    [750, 20, 0.1, 1.6, 1.6, 1.7, 330, 110],
  ]

  /// Table 13, AI for vitamins: E (mg α-TE), K (µg), pantothenic acid (mg),
  /// biotin (µg), B12 (µg). Choline isn't in the app.
  static let t13Keys = ["vitamin_e", "vitamin_k", "pantothenic_acid", "biotin", "vitamin_b12"]
  static let t13Female: [[Double]] = [[10, 65, 5, 40, 4], [10, 65, 5, 40, 4], [9, 60, 5, 40, 4], [9, 60, 5, 40, 4]]
  static let t13Male: [[Double]] = [[11, 75, 5, 40, 4], [11, 75, 5, 40, 4], [11, 70, 5, 40, 4], [11, 70, 5, 40, 4]]

  /// Table 14, RI for minerals: calcium (mg), iron (mg), zinc (mg), copper
  /// (printed in µg; the app keeps mg).
  static let t14Keys = ["calcium", "iron", "zinc", "copper"]
  static let t14Female: [[Double]] = [[1000, 15, 9.7, 900], [950, 15, 9.7, 900], [950, 8, 9.5, 900], [950, 7, 9.3, 900]]
  static let t14Male: [[Double]] = [[1000, 9, 12.7, 900], [950, 9, 12.7, 900], [950, 9, 12.4, 900], [950, 9, 12.1, 900]]

  /// Table 15, AI for minerals: phosphorus, potassium, magnesium (mg),
  /// iodine, selenium (µg), fluoride, manganese (mg), molybdenum (µg).
  static let t15Keys = ["phosphorus", "potassium", "magnesium", "iodine", "selenium", "fluoride", "manganese", "molybdenum"]
  static let t15Female: [[Double]] = [
    [550, 3500, 300, 150, 75, 3.2, 3, 65], [520, 3500, 300, 150, 75, 3.2, 3, 65],
    [520, 3500, 300, 150, 75, 3.1, 3, 65], [520, 3500, 300, 150, 75, 3.0, 3, 65],
  ]
  static let t15Male: [[Double]] = [
    [550, 3500, 350, 150, 90, 3.8, 3, 65], [520, 3500, 350, 150, 90, 3.7, 3, 65],
    [520, 3500, 350, 150, 90, 3.7, 3, 65], [520, 3500, 350, 150, 85, 3.5, 3, 65],
  ]

  /// The printed value for a key, sex and age (rows past > 70 repeat it).
  static func printed(_ key: String, _ sex: Sex, _ ageIndex: Int) -> (amount: Double, kind: NnrValue.Kind)? {
    let row = min(ageIndex, 3)
    let tables: [([String], [[Double]], [[Double]], NnrValue.Kind, Int)] = [
      (t12Keys, t12Female, t12Male, .ri, ageIndex),
      (t13Keys, t13Female, t13Male, .ai, row),
      (t14Keys, t14Female, t14Male, .ri, row),
      (t15Keys, t15Female, t15Male, .ai, row),
    ]
    for (keys, female, male, kind, r) in tables {
      guard let i = keys.firstIndex(of: key) else { continue }
      let v = (sex == .female ? female : male)[r][i]
      return (key == "copper" ? v / 1000 : v, kind)
    }
    return nil
  }

  @Test func everyAdultValueIsThePublishedOne() throws {
    for sex in [Sex.female, .male] {
      for (ai, age) in Self.ages.enumerated() {
        let values = try #require(Nnr.values(sex: sex, age: age))
        var seen: Set<String> = []
        for v in values {
          seen.insert(v.key)
          switch v.key {
          case "fiber":
            #expect(v.amount == 3 && v.perMJ && v.kind == .ri, "fibre, Box 6: at least 3 g/MJ")
          case "sodium":
            #expect(v.amount == 2000 && v.kind == .limit && v.unit == "mg", "sodium: the user's 2000 mg")
          default:
            let p = try #require(Self.printed(v.key, sex, ai), "\(v.key) isn't in Tables 12–15")
            #expect(v.amount == p.amount && v.kind == p.kind, "\(sex) \(age) \(v.key): \(v.amount), printed \(p.amount)")
            #expect(v.perMJ == (v.key == "thiamin" || v.key == "niacin"), "\(v.key) per MJ")
          }
        }
        let all = Set(Self.t12Keys + Self.t13Keys + Self.t14Keys + Self.t15Keys + ["fiber", "sodium"])
        #expect(seen == all, "\(sex) \(age): \(all.symmetricDifference(seen))")
      }
    }
  }

  /// Adults' upper levels as EFSA's Tables 1 and 3 print them. Magnesium
  /// (footnote g) and folate (footnote d: folic acid and L-5-MTHF salts)
  /// cover supplements and added forms only; vitamin A's covers preformed
  /// retinol from all sources (footnote e), compared on supplements only
  /// because food data gives vitamin A as one number with carotenes
  /// (decisions.md 2026-11-24 "Sources").
  @Test func everyUpperLevelIsEfsas() {
    let printed: [String: (Double, String, UpperLevel.Scope)] = [
      "vitamin_d": (100, "µg", .all), "calcium": (2500, "mg", .all), "zinc": (25, "mg", .all),
      "selenium": (255, "µg", .all), "iodine": (600, "µg", .all), "copper": (5, "mg", .all),
      "molybdenum": (600, "µg", .all),  // printed 0.6 mg
      "vitamin_b6": (12, "mg", .all), "vitamin_e": (300, "mg", .all), "magnesium": (250, "mg", .supplements),
      "folate": (1000, "µg", .supplements), "vitamin_a": (3000, "µg", .supplements),
    ]
    let ul = Nnr.upperLevels(age: 30) ?? []
    #expect(ul.count == printed.count)
    for u in ul {
      let p = printed[u.key]
      #expect(p.map { $0 == (u.amount, u.unit, u.scope) } == true, "\(u.key)")
    }
    #expect(Nnr.upperLevels(age: 17) == nil)
  }

  /// Box 6's 25 and 35 g; with no sex or neither, both.
  @Test func fibreAimFollowsYourSex() {
    #expect(Nnr.fibreAimText(.male) == "aim ≥ 35 g")
    #expect(Nnr.fibreAimText(.female) == "aim ≥ 25 g")
    #expect(Nnr.fibreAimText(.intersex) == "aim ≥ 25–35 g")
    #expect(Nnr.fibreAimText(.unspecified) == "aim ≥ 25–35 g")
    #expect(Nnr.fibreAimText(nil) == "aim ≥ 25–35 g")
  }
}

/// Methylfolate on a supplement label counts as folate, 1 : 1, and toward
/// the 1000 µg supplement upper level (the user's 18 and 4a, 2026-12-07).
@Suite struct MethylfolateTests {
  @Test func methylfolateLinesCountAsFolate() {
    for line in [
      "L-methylfolate 400 µg", "Folate (as L-methylfolate) 400 µg", "Methylfolate 400 mcg", "L-5-MTHF 400 µg",
      "5-MTHF 400 µg", "Levomefolate 400 µg", "Levomefolic acid 400 µg", "Metyylifolaatti 400 µg",
    ] {
      let r = Micros.parseMicroText(line)
      #expect(r.micros.map(\.key) == ["folate"] && r.micros.first?.amount == 400, "\(line)")
    }
  }

  /// 1200 µg a day from a supplement is over the 1000 µg level; 800 isn't.
  @Test func methylfolateCountsTowardTheSupplementUpperLevel() throws {
    let values = try #require(Nnr.values(sex: .female, age: 30))
    let food = GapItem(grams: 100, kcal100g: 2000, fiber100g: nil, micros100: [])
    func above(_ dose: Int) throws -> NutrientGap.AboveUpper? {
      let micros = Micros.parseMicroText("L-methylfolate \(dose) µg").micros
      #expect(micros.map(\.amount) == [Double(dose)])
      let r = try #require(
        NutrientGaps.compute(
          days: [[food]], values: values, extra: [GapExtra(intake: micros)], upper: Nnr.upperLevels(age: 30)))
      return r.gaps.first { $0.key == "folate" }?.aboveUpper
    }
    #expect(try above(1200)?.avg == 1200)
    #expect(try above(800) == nil)
  }
}
