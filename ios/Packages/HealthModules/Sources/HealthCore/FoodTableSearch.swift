// Searching the bundled food tables (FoodTables.swift reads them): the
// fold shared with scripts/food-tables.mts, and the ranking of matches.
// Tested in FoodTablesTests.
import Foundation

extension FoodTables {
  // MARK: Search

  /// Lower case, accents off (ä → a), anything but letters and digits a
  /// space: the same fold as scripts/food-tables.mts, whose `search` column
  /// holds the names folded.
  public static func fold(_ s: String) -> String {
    var out = ""
    var space = false
    for u in s.decomposedStringWithCanonicalMapping.unicodeScalars {
      switch u.properties.generalCategory {
      case .nonspacingMark, .spacingMark, .enclosingMark: continue
      default: break
      }
      if u.properties.isAlphabetic || u.properties.numericType != nil {
        if space && !out.isEmpty { out.append(" ") }
        space = false
        out.unicodeScalars.append(u)
      } else {
        space = true
      }
    }
    return out.lowercased()
  }

  /// The words searched for: folded, one-letter words dropped unless
  /// nothing else is left.
  public static func words(_ query: String) -> [String] {
    let all = fold(query).split(separator: " ").map(String.init)
    let long = all.filter { $0.count > 1 }
    return long.isEmpty ? all : long
  }

  /// USDA "enriched" grain entries (flour, pasta, bread, cereals and snacks
  /// made with enriched flour) stay out of the search: US fortification
  /// isn't Nordic food. "Unenriched" ones stay in.
  public static func hidden(_ food: TableFood) -> Bool {
    food.table == .usda && fold(food.nameEn).split(separator: " ").contains("enriched")
  }

  /// How well a food's names match: more query words found first, then
  /// the whole name, the name's start, words starting with each query word,
  /// anywhere.
  static func textRank(_ food: TableFood, _ words: [String]) -> (found: Int, tier: Int) {
    textRank(names: [food.nameFi, food.nameEn].compactMap { $0 }.map(fold), words)
  }

  /// The same over folded names (a profile's names and search words).
  static func textRank(names: [String], _ words: [String]) -> (found: Int, tier: Int) {
    let all = names.joined(separator: " ")
    let found = words.filter { all.contains($0) }.count
    let q = words.joined(separator: " ")
    let tier = names.map { n -> Int in
      if n == q { return 0 }
      if n.hasPrefix(q) { return 1 }
      let nw = n.split(separator: " ")
      if words.allSatisfy({ w in nw.contains { $0.hasPrefix(w) } }) { return 2 }
      return 3
    }.min() ?? 3
    return (found, tier)
  }

  /// How far a food's macros are from the form's, in grams (kcal ÷ 9);
  /// only the values both have.
  public static func macroDistance(_ food: TableFood, form: [MacroKey: Double]) -> Double {
    var d = 0.0
    for k in [MacroKey.kcal, .fat, .carbs, .protein] {
      guard let a = form[k], let b = food.macro(k) else { continue }
      d += abs(a - b) / (k == .kcal ? 9 : 1)
    }
    return d
  }

  /// A food whose values agree with the form's by the "Differs from the
  /// label" rule (`macroWarning`): at least one of kcal, fat, carbs and
  /// protein in both, none of those differing. An empty form fits nothing.
  public static func fits(_ food: TableFood, form: [MacroKey: Double]) -> Bool {
    let shared = [MacroKey.kcal, .fat, .carbs, .protein].contains { form[$0] != nil && food.macro($0) != nil }
    return shared && macroWarning(food, form: form) == nil
  }

  /// Matches from one table or several, ranked together (2026-11-15): more
  /// query words found; the foods that fit the form's values; how well the
  /// name matches; Fineli, Matvaretabellen, USDA; the closest values; the
  /// shorter name. Hidden foods left out.
  public static func rank(_ foods: [TableFood], query: String, form: [MacroKey: Double], limit: Int = 50) -> [TableFood] {
    let w = words(query)
    guard !w.isEmpty else { return [] }
    let order = Dictionary(uniqueKeysWithValues: FoodTable.allCases.enumerated().map { ($1, $0) })
    typealias Key = (found: Int, fit: Int, tier: Int, table: Int, distance: Double, length: Int, code: String)
    let keyed: [(food: TableFood, key: Key)] = foods.compactMap { f in
      guard !hidden(f) else { return nil }
      let t = textRank(f, w)
      guard t.found > 0 else { return nil }
      let key: Key = (
        -t.found, fits(f, form: form) ? 0 : 1, t.tier, order[f.table]!, macroDistance(f, form: form), f.title.count, f.code
      )
      return (f, key)
    }
    return keyed.sorted { a, b in
      let (x, y) = (a.key, b.key)
      if x.found != y.found { return x.found < y.found }
      if x.fit != y.fit { return x.fit < y.fit }
      if x.tier != y.tier { return x.tier < y.tier }
      if x.table != y.table { return x.table < y.table }
      if x.distance != y.distance { return x.distance < y.distance }
      if x.length != y.length { return x.length < y.length }
      return x.code < y.code
    }
    .prefix(limit).map(\.food)
  }

  /// An all-capitals name (Fineli's) in sentence case; others as published.
  public static func displayName(_ s: String) -> String {
    guard s == s.uppercased(), s != s.lowercased() else { return s }
    let lower = s.lowercased()
    return lower.prefix(1).uppercased() + lower.dropFirst()
  }
}
