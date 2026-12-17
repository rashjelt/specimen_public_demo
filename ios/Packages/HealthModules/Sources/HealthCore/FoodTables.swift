// The food tables bundled in Specimen (Food plan step 2a, 2026-11-13): Fineli,
// Matvaretabellen and USDA SR Legacy, read from FoodTables.sqlite
// (scripts/food-tables.mts). The rules are the user's own,
// docs/nutrition-data.md: Fineli first, then Matvaretabellen, then USDA
// only for what the Nordic tables lack; the never-included lines; B3 as
// preformed niacin; zeros left out; the Check: line (search in
// FoodTableSearch.swift). Pure functions, tested
// in FoodTablesTests; HealthData reads the file (FoodTablesData.swift).
import Foundation

/// The three tables, in priority order.
public enum FoodTable: String, Sendable, CaseIterable, Hashable, Codable {
  case fineli, matvaretabellen, usda

  /// As shown after a value ("Iron 4.1 mg, Fineli") and in the Check: line.
  public var label: String {
    switch self {
    case .fineli: "Fineli"
    case .matvaretabellen: "Matvaretabellen"
    case .usda: "USDA"
    }
  }
}

/// One food of a table, its values per 100 g by column name ("Iron mg"), as
/// published; a column left empty there (not analysed) is absent here.
public struct TableFood: Sendable, Equatable, Identifiable, Hashable {
  public let table: FoodTable
  /// FOODID (Fineli, Matvaretabellen, as text: "05.034") or FDCID (USDA).
  public let code: String
  public let nameFi: String?
  public let nameEn: String
  public let category: String?
  public let values: [String: Double]

  public init(table: FoodTable, code: String, nameFi: String? = nil, nameEn: String, category: String? = nil, values: [String: Double]) {
    self.table = table
    self.code = code
    self.nameFi = nameFi
    self.nameEn = nameEn
    self.category = category
    self.values = values
  }

  /// Saved with each value it gives: "fineli:11005".
  public var source: String { "\(table.rawValue):\(code)" }
  public var id: String { source }

  public func macro(_ k: MacroKey) -> Double? { values[FoodTables.macroColumn[k]!] }

  /// "4 grain flakes": the English name (English only, 2026-11-16). Fineli's
  /// Finnish name still counts in the search (`FoodTables.search`).
  public var title: String { FoodTables.displayName(nameEn) }

  /// The name for the ingredient form's Name field.
  public var names: FoodName { FoodName(title) }

  /// "362 kcal, F 6.5, C 60, P 12" per 100 g, "–" where the table has none.
  public var macroLine: String {
    func n(_ k: MacroKey) -> String { macro(k).map { Format.metric($0) } ?? "–" }
    return "\(n(.kcal)) kcal, F \(n(.fat)), C \(n(.carbs)), P \(n(.protein))"
  }
}

public enum FoodTables {
  /// When a value differs from the label: by more than `share` and by more
  /// than `kcal` (energy) or `grams` (fat, carbs, protein). The app's own
  /// rule (EU law sets no energy tolerance); `scripts/food-tables.mts`
  /// keeps a copy, held equal by `scripts/food-tables.test.ts`.
  public static let labelDiffers = (share: 0.1, kcal: 20.0, grams: 2.0)  // science: decisions.md 2026-12-07

  /// The main label values in the tables (the form's own, never filled).
  public static let macroColumn: [MacroKey: String] = [
    .kcal: "Energy kcal", .fat: "Total Fat g", .carbs: "Carbohydrates g", .protein: "Protein g", .fiber: "Dietary Fiber g",
  ]

  // MARK: Columns

  /// What a table column becomes in the ingredient's list.
  public enum ColumnRule: Sendable, Equatable {
    /// Energy and the main values: the form's, from the label.
    case macro
    /// Saturated, mono, poly, sugars: the form's "Of which" fields, not the list.
    case ofWhich
    /// docs/nutrition-data.md → Never included, or not a nutrient line there.
    case never
    case nutrient(name: String, unit: String)
  }

  static let macroColumns: Set<String> = ["Energy kJ", "Energy kcal", "Protein g", "Carbohydrates g", "Dietary Fiber g", "Total Fat g"]
  static let ofWhichColumns: Set<String> = ["Saturated Fat g", "Monounsaturated Fat g", "Polyunsaturated Fat g", "Sugars g"]

  /// Never included (docs/nutrition-data.md → Profile format rules), by name
  /// folded, so a later table's column with one of these names stays out
  /// too. Alcohol, sugar alcohols and DPA are columns the document's fixed
  /// order doesn't list.
  static let neverNames: [String] = [
    "water", "net carbs", "net carbohydrates", "salt", "salt equivalent", "niacin equivalents", "niacin equivalent",
    "total fatty acids", "fatty acids total", "total carotenoids", "carotenoids total", "retinol", "soluble fiber",
    "insoluble fiber", "soluble fibre", "insoluble fibre", "glucose", "fructose", "sucrose", "lactose", "maltose",
    "galactose", "casein", "whey", "whey protein", "linoleic acid", "alpha linolenic acid", "ala", "arachidonic acid",
    "alcohol", "sugar alcohols", "dpa",
  ]
  static let never: Set<String> = Set(neverNames.map(fold))

  /// The document's names for the table columns the app has no definition
  /// for (sentence case: "Aspartic acid", "Lutein + zeaxanthin").
  static let renames: [String: String] = [
    "Aspartic Acid": "Aspartic acid", "Glutamic Acid": "Glutamic acid", "Organic Acids": "Organic acids",
    "Beta-Carotene": "Beta-carotene", "Alpha-Carotene": "Alpha-carotene", "Beta-Cryptoxanthin": "Beta-cryptoxanthin",
    "Lutein + Zeaxanthin": "Lutein + zeaxanthin",
  ]

  /// "Iron mg" → nutrient Iron in mg. A column's unit is its last word.
  public static func rule(_ column: String) -> ColumnRule {
    if macroColumns.contains(column) { return .macro }
    if ofWhichColumns.contains(column) { return .ofWhich }
    guard let space = column.lastIndex(of: " ") else { return .never }
    let name = String(column[..<space])
    let unit = String(column[column.index(after: space)...])
    guard ["g", "mg", "µg"].contains(unit), !never.contains(fold(name)) else { return .never }
    return .nutrient(name: renames[name] ?? name, unit: unit)
  }

  /// A table food's micronutrients for the ingredient's list, each with
  /// its source, zeros included (`zero` true): a zero is an analysed value,
  /// so a later table doesn't fill it, but it isn't listed.
  /// "Vitamin B3" is the column of preformed niacin (the CSVs carry no
  /// niacin equivalents), so it lands on Niacin (B3) as it is.
  public static func analysed(_ food: TableFood) -> [(micro: Micro, zero: Bool)] {
    food.values.keys.sorted().compactMap { column in
      guard case .nutrient(let name, let unit) = rule(column), let v = food.values[column],
        var m = Micros.make(name, v, unit)
      else { return nil }
      m.source = food.source
      return (m, v == 0)
    }
  }

  // MARK: The fill

  /// A value from a table ("fineli:…"), as against one typed, pasted or
  /// saved before this step: those are never replaced.
  public static func tableOf(_ source: String?) -> FoodTable? {
    guard let source, let colon = source.firstIndex(of: ":") else { return nil }
    return FoodTable(rawValue: String(source[..<colon]))
  }

  /// The table food each table's values came from, as saved ("fineli" →
  /// "11005"): the picks of an ingredient filled before.
  public static func picked(_ micros: [Micro]) -> [FoodTable: String] {
    var out: [FoodTable: String] = [:]
    for m in micros {
      guard let s = m.source, let t = tableOf(s), out[t] == nil else { continue }
      out[t] = String(s.dropFirst(t.rawValue.count + 1))
    }
    return out
  }

  /// Never these from USDA when Fineli has a value (Finnish selenium
  /// fertiliser, iodine and vitamin D fortification).
  public static let nordicOnly: Set<String> = ["selenium", "iodine", "vitamin_d"]

  /// The ingredient's list after a pick: its own values kept as they are,
  /// every filled value worked out again from the picks, Fineli first, then
  /// Matvaretabellen, then USDA for what both lack. Picking another food
  /// replaces the earlier one's values, never a value from the form.
  /// With a profile (step 2b) whose Fineli food is picked: its "take this
  /// nutrient from that table" lines first, while that table's pick is the
  /// linked food, and its estimates last, for what no table has.
  /// `zeros`: the analysed zeros listed too (amount 0), for a mix (step
  /// 2c), where a zero counts as a value and a gap doesn't.
  public static func fill(
    _ current: [Micro], picks: [FoodTable: TableFood], profile: FoodProfile? = nil, zeros: Bool = false
  ) -> [Micro] {
    let own = current.filter { !isFilled($0.source) }
    var taken = Set(own.map(Micros.sameNutrient))
    let fineliHas = Set(picks[.fineli].map { analysed($0).map(\.micro.key) } ?? [])
    let profile = profile.flatMap { picks[.fineli]?.code == $0.food.code ? $0 : nil }
    var add: [Micro] = []
    func take(_ m: Micro, zero: Bool) {
      let k = Micros.sameNutrient(m)
      if taken.contains(k) { return }
      taken.insert(k)
      if !zero || zeros { add.append(m) }
    }
    for (column, table) in (profile?.prefer ?? [:]).sorted(by: { $0.key < $1.key }) {
      guard let food = picks[table], profile?.links[table] == food.code, let v = food.values[column],
        case .nutrient(let name, let unit) = rule(column), var m = Micros.make(name, v, unit)
      else { continue }
      m.source = food.source
      take(m, zero: v == 0)
    }
    for table in FoodTable.allCases {
      guard let food = picks[table] else { continue }
      for (m, zero) in analysed(food) {
        if table == .usda, nordicOnly.contains(m.key), fineliHas.contains(m.key) { continue }
        take(m, zero: zero)
      }
    }
    for m in profile.map(estimates) ?? [] { take(m, zero: false) }
    return Micros.merge(own + add)
  }

  /// "Fineli", "entered", "estimate", "Fineli and USDA" (a mix), "Open Food
  /// Facts" (step 3), nil for a value saved before step 2a; any other
  /// source shows as saved.
  public static func sourceLabel(_ source: String?) -> String? {
    guard let source else { return nil }
    if source.hasPrefix(estimatePrefix) { return "estimate" }
    if source == OpenFoodFacts.source { return OpenFoodFacts.label }
    if let parts = FoodMix.parts(source) { return FoodMix.label(parts) }
    return tableOf(source)?.label ?? source
  }

  public static let entered = "entered"

  // MARK: The warning

  /// Under a picked food whose kcal, fat, carbs or protein differs from
  /// the form's by `labelDiffers`: "Differs from the label: fat 12 g,
  /// label 3 g". Only informs: the form's values are never replaced by a
  /// table's.
  public static func macroWarning(_ food: TableFood, form: [MacroKey: Double]) -> String? {
    let order: [(MacroKey, String)] = [(.kcal, "energy"), (.fat, "fat"), (.carbs, "carbs"), (.protein, "protein")]
    let rule = labelDiffers
    let parts = order.compactMap { k, word -> String? in
      guard let label = form[k], let table = food.macro(k) else { return nil }
      let d = abs(table - label)
      guard d > rule.share * label, d > (k == .kcal ? rule.kcal : rule.grams) else { return nil }
      let unit = k == .kcal ? "kcal" : "g"
      return "\(word) \(Format.amount(table)) \(unit), label \(Format.amount(label)) \(unit)"
    }
    return parts.isEmpty ? nil : "Differs from the label: \(parts.joined(separator: "; "))"
  }

  // MARK: The Check: line

  /// Daily need per nutrient key in its catalogue unit, from the app's NNR
  /// values: a limit (sodium) isn't a need, and a per-MJ value needs the
  /// day's energy (the calorie target), else it's left out.
  public static func dailyNeeds(_ values: [NnrValue], dailyKcal: Double?) -> [String: Double] {
    var out: [String: Double] = [:]
    for v in values where v.kind != .limit {
      if v.perMJ {
        guard let kcal = dailyKcal, kcal > 0 else { continue }
        out[v.key] = v.amount * kcal * NutrientGaps.kjPerKcal / 1000
      } else {
        out[v.key] = v.amount
      }
    }
    return out
  }

  /// Finland–US differences the document expects (selenium fertiliser,
  /// iodine and vitamin D fortification), not flagged between Fineli and USDA.
  public static let expectedFinlandUS: Set<String> = ["selenium", "iodine", "vitamin_d"]

  /// "Check: Iodine Fineli 20 µg, Matvaretabellen 0.7 µg" when two picked
  /// tables differ by more than 2× on a nutrient above about 5 % of daily
  /// need per 100 g; nil when nothing is flagged. Fineli against
  /// Matvaretabellen first (the stronger warning), then the rest; a
  /// nutrient without a need isn't checked.
  public static func checkLine(_ picks: [FoodTable: TableFood], needs: [String: Double]) -> String? {
    var byTable: [FoodTable: [String: Micro]] = [:]
    for (t, food) in picks {
      for (m, _) in analysed(food) where needs[m.key] != nil { byTable[t, default: [:]][m.key] = m }
    }
    let tables = FoodTable.allCases.filter { picks[$0] != nil }
    var strong: [String: Set<FoodTable>] = [:]
    var weak: [String: Set<FoodTable>] = [:]
    for (i, a) in tables.enumerated() {
      for b in tables.dropFirst(i + 1) {
        for (key, need) in needs {
          guard let x = byTable[a]?[key], let y = byTable[b]?[key],
            let yv = Micros.convert(y.amount, from: y.unit, to: x.unit)
          else { continue }
          if a == .fineli, b == .usda, expectedFinlandUS.contains(key) { continue }
          let hi = max(x.amount, yv)
          let lo = min(x.amount, yv)
          guard hi > 2 * lo, hi > 0.05 * need else { continue }
          if a == .fineli && b == .matvaretabellen {
            strong[key, default: []].formUnion([a, b])
          } else {
            weak[key, default: []].formUnion([a, b])
          }
        }
      }
    }
    func entries(_ flagged: [String: Set<FoodTable>]) -> [String] {
      flagged.keys.sorted { (Micros.order[$0] ?? .max, $0) < (Micros.order[$1] ?? .max, $1) }.map { key in
        let values = tables.filter { flagged[key]!.contains($0) }.compactMap { t in
          byTable[t]?[key].map { "\(t.label) \(Format.amount($0.amount)) \($0.unit)" }
        }
        let name = byTable.values.lazy.compactMap { $0[key]?.name }.first ?? key
        return "\(name) \(values.joined(separator: ", "))"
      }
    }
    let all = entries(strong) + entries(weak.filter { strong[$0.key] == nil })
    return all.isEmpty ? nil : "Check: \(all.joined(separator: "; "))"
  }
}
