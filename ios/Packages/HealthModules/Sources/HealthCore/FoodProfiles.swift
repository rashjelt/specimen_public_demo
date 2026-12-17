// Food profiles, the crosswalk and the review switch (Food plan step 2b,
// 2026-11-13). A profile is a Fineli food under a name from Fineli, with its
// search words, its linked Matvaretabellen and USDA foods (the crosswalk),
// any "take this nutrient from that table" line and literature estimates
// (data/food-profiles/, checked and bundled by scripts/food-tables.mts). It
// holds IDs and estimates only: the values are worked out at the pick by
// `FoodTables.fill`, so the rules exist once. Pure functions, tested in
// FoodProfilesTests; HealthData reads them (FoodTablesData.swift).
import Foundation

/// A nutrient no table has, from a study, as the profile file gives it.
public struct ProfileEstimate: Sendable, Equatable, Hashable, Codable {
  public let nutrient: String
  public let amount: Double
  public let unit: String

  public init(nutrient: String, amount: Double, unit: String) {
    self.nutrient = nutrient
    self.amount = amount
    self.unit = unit
  }
}

public struct FoodProfile: Sendable, Equatable, Hashable, Identifiable {
  /// The file's name ("oat-flakes"), saved with its estimates.
  public let id: String
  public let nameFi: String
  public let nameEn: String
  /// The names and search words, folded (`FoodTables.fold`).
  public let search: String
  /// The Fineli food, with its kcal and macros for the row (and every value
  /// once read whole).
  public let food: TableFood
  /// The crosswalk's linked foods ("matvaretabellen" → "05.034").
  public let links: [FoodTable: String]
  /// "Take this nutrient from that table": column ("Iodine µg") → table.
  public let prefer: [String: FoodTable]
  public let estimates: [ProfileEstimate]

  public init(
    id: String, nameFi: String, nameEn: String, search: String, food: TableFood, links: [FoodTable: String] = [:],
    prefer: [String: FoodTable] = [:], estimates: [ProfileEstimate] = []
  ) {
    self.id = id
    self.nameFi = nameFi
    self.nameEn = nameEn
    self.search = search
    self.food = food
    self.links = links
    self.prefer = prefer
    self.estimates = estimates
  }

  /// "4-grain flakes": the English name (English only, 2026-11-16); the
  /// Finnish one still counts in the search.
  public var title: String { nameEn }
}

extension FoodTables {
  // MARK: Sources

  /// Saved with a profile's estimate: "estimate:oat-flakes".
  public static let estimatePrefix = "estimate:"

  /// A value the fill wrote (a table's or an estimate), as against one
  /// typed, pasted or saved before step 2a: only these are ever replaced.
  public static func isFilled(_ source: String?) -> Bool {
    tableOf(source) != nil || source?.hasPrefix(estimatePrefix) == true || FoodMix.parts(source) != nil
  }

  /// Listed under "Estimates from studies": a profile's estimate, or a
  /// mix's value made of estimates only.
  public static func isEstimate(_ source: String?) -> Bool {
    source?.hasPrefix(estimatePrefix) == true || FoodMix.parts(source) == [FoodMix.estimatePart]
  }

  /// The profile whose estimates an ingredient carries, as saved.
  public static func profileId(_ micros: [Micro]) -> String? {
    micros.lazy.compactMap { m -> String? in
      guard let s = m.source, s.hasPrefix(estimatePrefix) else { return nil }
      return String(s.dropFirst(estimatePrefix.count))
    }.first
  }

  /// A profile's estimates as list values, each "estimate:<profile>".
  public static func estimates(_ p: FoodProfile) -> [Micro] {
    p.estimates.compactMap { e in
      guard var m = Micros.make(e.nutrient, e.amount, e.unit) else { return nil }
      m.source = estimatePrefix + p.id
      return m
    }
  }

  // MARK: Picks

  /// After a Fineli pick, each gap table's food: the new food's link where
  /// it has one; where it has none, a food the previous link brought goes
  /// and one picked by hand stays. `auto` is the gap tables whose pick came
  /// with a link.
  public static func gapPicks(
    _ picks: [FoodTable: String], auto: Set<FoodTable>, links: [FoodTable: String]
  ) -> (picks: [FoodTable: String], auto: Set<FoodTable>) {
    var out = picks
    var linked = auto
    for t in [FoodTable.matvaretabellen, .usda] {
      if let code = links[t] {
        out[t] = code
        linked.insert(t)
      } else if linked.contains(t) {
        out[t] = nil
        linked.remove(t)
      }
    }
    return (out, linked)
  }

  /// The empty kcal, fat, carbs, fibre and protein fields a Fineli pick
  /// fills (Food plan 10b): never one with a value.
  public static func macroFill(_ fineli: TableFood, empty: Set<MacroKey>) -> [MacroKey: Double] {
    var out: [MacroKey: Double] = [:]
    for k in empty { if let v = fineli.macro(k) { out[k] = v } }
    return out
  }

  /// A food's grey line in the food tables' lists: "362 kcal, F 6.5, C 60,
  /// P 12 per 100 g", its table after when the list mixes tables, and
  /// ", close to the label" when its values agree with the form's
  /// (`fits`, the barcode audit 2026-11-16).
  public static func rowLine(_ food: TableFood, form: [MacroKey: Double], table: Bool) -> String {
    "\(food.macroLine) per 100 g\(table ? ", \(food.table.label)" : "")\(fits(food, form: form) ? ", close to the label" : "")"
  }

  /// A table's number as published, for a field or a line: "58.785", "336".
  public static func plain(_ x: Double) -> String {
    var s = "\(x)"
    if s.contains("e") {
      s = String(format: "%.12f", x)
      while s.hasSuffix("0") { s.removeLast() }
    }
    if s.hasSuffix(".0") { s.removeLast(2) }
    if s.hasSuffix(".") { s.removeLast() }
    return s
  }

  // MARK: Search

  /// The profiles matching a search, ranked like the tables (more words
  /// found, then the whole name, its start, word starts), then the name.
  public static func rankProfiles(_ all: [FoodProfile], query: String, limit: Int = 10) -> [FoodProfile] {
    let w = words(query)
    guard !w.isEmpty else { return [] }
    return all.compactMap { p -> (FoodProfile, Int, Int)? in
      let names = [fold(p.nameFi), fold(p.nameEn), p.search]
      let found = w.filter { p.search.contains($0) }.count
      guard found > 0 else { return nil }
      return (p, -found, textRank(names: names, w).tier)
    }
    .sorted { a, b in
      if a.1 != b.1 { return a.1 < b.1 }
      if a.2 != b.2 { return a.2 < b.2 }
      return a.0.title < b.0.title
    }
    .prefix(limit).map(\.0)
  }

  // MARK: Review (Settings → Food, "Review filled nutrients before adding")

  /// "Iron 4.1 mg, Fineli": a filled value as a paste-box line.
  public static func reviewLine(_ m: Micro) -> String {
    "\(m.name) \(plain(m.amount)) \(m.unit), \(sourceLabel(m.source) ?? entered)"
  }

  /// "Energy 336 kcal, Fineli", "Fat 3.36 g, Fineli": the empty fields' values,
  /// in the label's order; the paste box reads them back into the fields.
  public static func macroLines(_ values: [MacroKey: Double], source: String) -> [String] {
    let order: [(MacroKey, String, String)] = [
      (.kcal, "Energy", "kcal"), (.fat, "Fat", "g"), (.carbs, "Carbohydrates", "g"), (.fiber, "Fibre", "g"),
      (.protein, "Protein", "g"),
    ]
    return order.compactMap { k, word, unit in values[k].map { "\(word) \(plain($0)) \(unit), \(source)" } }
  }

  /// What a fill adds to the list or changes in it, as paste-box lines, each
  /// with the value it stands for.
  public static func offered(_ filled: [Micro], current: [Micro]) -> [(line: String, micro: Micro)] {
    let have = Set(current)
    return filled.filter { isFilled($0.source) && !have.contains($0) }.map { (reviewLine($0), $0) }
  }

  /// "Add pasted lines" after a fill: an offered line left as it was keeps
  /// its value and source; every other line has its source taken off
  /// (", Fineli") and is read as typed, so it becomes "entered".
  /// `Micros.parseLabelText`, pinned by the fixtures, reads `text`.
  public static func readReviewed(_ paste: String, offered: [String: Micro]) -> (kept: [Micro], text: String) {
    var kept: [Micro] = []
    var rest: [String] = []
    for line in paste.components(separatedBy: "\n") {
      let t = line.trimmingCharacters(in: .whitespaces)
      if let m = offered[t] {
        kept.append(m)
      } else {
        rest.append(withoutSource(t))
      }
    }
    return (kept, rest.joined(separator: "\n"))
  }

  /// Every source a line can end with, the longest first: a table, an
  /// estimate, "entered", a mix's "Fineli, Matvaretabellen and USDA" and
  /// Open Food Facts.
  static let sourceWords: [String] = {
    let parts = FoodTable.allCases.map(\.rawValue) + [FoodMix.estimatePart]
    let mixes = (1..<(1 << parts.count)).map { bits in FoodMix.label(parts.indices.filter { bits & (1 << $0) != 0 }.map { parts[$0] }) }
    return Array(Set(mixes + [entered, OpenFoodFacts.label])).sorted { $0.count > $1.count }
  }()

  /// "Iron 5 mg, Fineli" → "Iron 5 mg"; "Iron 5 mg, Fineli and USDA" too.
  public static func withoutSource(_ line: String) -> String {
    let lower = line.lowercased()
    for w in sourceWords {
      guard lower.hasSuffix(w.lowercased()) else { continue }
      let head = line.dropLast(w.count).trimmingCharacters(in: .whitespaces)
      if head.hasSuffix(",") { return String(head.dropLast()).trimmingCharacters(in: .whitespaces) }
    }
    return line
  }
}
