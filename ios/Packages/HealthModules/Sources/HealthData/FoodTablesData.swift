// The food tables bundled in Specimen (Food plan step 2a, 2026-11-13):
// FoodTables.sqlite, built by scripts/food-tables.mts from the CSVs in
// data/food-tables/, opened read-only. One table per CSV with its columns as
// published (values as the CSV's text, NULL = not analysed) and `search`,
// the names folded (FoodTables.fold). The rules are in HealthCore
// (FoodTables.swift).
import Foundation
import GRDB
import HealthCore

public final class FoodTablesFile: Sendable {
  let queue: DatabaseQueue

  public init(path: String) throws {
    var config = Configuration()
    config.readonly = true
    queue = try DatabaseQueue(path: path, configuration: config)
  }

  /// Each table's ID, Finnish name and category columns.
  static let columns: [FoodTable: (id: String, fi: String?, category: String?)] = [
    .fineli: ("FOODID", "Name FI", nil), .matvaretabellen: ("FOODID", nil, "Food Group"), .usda: ("FDCID", nil, "Category"),
  ]
  /// Text, and a profile row's own columns: none is a table value.
  static let textColumns: Set<String> = [
    "FOODID", "FDCID", "NDB", "Name FI", "Name EN", "Food Group", "Category", "search", "id", "name_fi", "name_en", "prefer",
    "estimates", "link_matvaretabellen", "link_usda",
  ]
  static let listed: [String] = [MacroKey.kcal, .fat, .carbs, .protein].map { FoodTables.macroColumn[$0]! }

  static func quote(_ column: String) -> String { "\"\(column.replacingOccurrences(of: "\"", with: "\"\""))\"" }

  /// Foods with any of the query's words in their names, ranked
  /// (`FoodTables.rank`), each with its kcal and macros only. A LIKE over
  /// the folded names, not FTS5 (the system SQLite has it): it finds a word
  /// inside a Finnish compound ("hiutale" in "kaurahiutale"), which FTS5's
  /// word index doesn't, and a whole table is 14 000 short names at most.
  public func search(_ table: FoodTable, query: String, form: [MacroKey: Double]) throws -> [TableFood] {
    try search([table], query: query, form: form)
  }

  /// Several tables' matches ranked together once (2026-11-15), so a food
  /// that fits the form's values in any table can lead the list.
  public func search(_ tables: [FoodTable], query: String, form: [MacroKey: Double]) throws -> [TableFood] {
    let found = try tables.flatMap { try candidates($0, query: query) }
    return FoodTables.rank(found, query: query, form: form)
  }

  /// One table's foods with any of the query's words, unranked.
  func candidates(_ table: FoodTable, query: String) throws -> [TableFood] {
    let words = FoodTables.words(query)
    guard !words.isEmpty else { return [] }
    let c = Self.columns[table]!
    let select = ([c.id, "Name EN"] + [c.fi, c.category].compactMap { $0 } + Self.listed).map(Self.quote).joined(separator: ", ")
    // A word under 3 letters only at a word's start: "a" anywhere is most of
    // USDA (286 ms to rank in a debug build, 2026-11-13), and noise.
    let short = words.filter { $0.count < 3 }
    let long = words.filter { $0.count >= 3 }
    let conditions = long.map { _ in "search LIKE ?" } + short.map { _ in "(search LIKE ? OR search LIKE ?)" }
    let arguments = long.map { "%\($0)%" } + short.flatMap { ["\($0)%", "% \($0)%"] }
    let sql = "SELECT \(select) FROM \(table.rawValue) WHERE \(conditions.joined(separator: " OR "))"
    let rows = try queue.read { db in
      try Row.fetchAll(db, sql: sql, arguments: StatementArguments(arguments))
    }
    return rows.map { Self.food(table, $0) }
  }

  /// One food with every value it has.
  public func food(_ table: FoodTable, code: String) throws -> TableFood? {
    let c = Self.columns[table]!
    return try queue.read { db in
      try Row.fetchOne(db, sql: "SELECT * FROM \(table.rawValue) WHERE \(Self.quote(c.id)) = ?", arguments: [code])
    }.map { Self.food(table, $0) }
  }

  /// Every profile (step 2b), each with its Fineli food's names, kcal and
  /// macros, and its crosswalk links: a few dozen rows, read once per sheet.
  public func profiles() throws -> [FoodProfile] {
    let macros = Self.listed.map { "f.\(Self.quote($0))" }.joined(separator: ", ")
    let sql = """
      SELECT p.id, p.name_fi, p.name_en, p.search, p.prefer, p.estimates, f.FOODID, f."Name FI", f."Name EN", \(macros),
        c.matvaretabellen AS link_matvaretabellen, c.usda AS link_usda
      FROM profiles p JOIN fineli f ON f.FOODID = p.fineli LEFT JOIN crosswalk c ON c.fineli = p.fineli
      ORDER BY p.id
      """
    let rows = try queue.read { db in try Row.fetchAll(db, sql: sql) }
    return rows.map { row in
      let prefer = (try? JSONDecoder().decode([String: String].self, from: Data((row["prefer"] as String? ?? "{}").utf8))) ?? [:]
      let estimates =
        (try? JSONDecoder().decode([ProfileEstimate].self, from: Data((row["estimates"] as String? ?? "[]").utf8))) ?? []
      var links: [FoodTable: String] = [:]
      for t in [FoodTable.matvaretabellen, .usda] { links[t] = row["link_\(t.rawValue)"] }
      return FoodProfile(
        id: row["id"], nameFi: row["name_fi"], nameEn: row["name_en"], search: row["search"], food: Self.food(.fineli, row),
        links: links, prefer: prefer.compactMapValues { FoodTable(rawValue: $0) }, estimates: estimates)
    }
  }

  /// A Fineli food's linked Matvaretabellen and USDA foods (the crosswalk).
  public func links(fineli code: String) throws -> [FoodTable: String] {
    let row = try queue.read { db in
      try Row.fetchOne(db, sql: "SELECT matvaretabellen, usda FROM crosswalk WHERE fineli = ?", arguments: [code])
    }
    var out: [FoodTable: String] = [:]
    for t in [FoodTable.matvaretabellen, .usda] { out[t] = row?[t.rawValue] }
    return out
  }

  /// The Open Food Facts list (Food plan step 3): ingredient ids and
  /// category tags → a table food, skip or ferment, about a hundred rows.
  public func openFoodFactsLinks() throws -> OFFLinks {
    let rows = try queue.read { db in try Row.fetchAll(db, sql: "SELECT kind, id, food_table, code FROM openfoodfacts") }
    var out = OFFLinks()
    for row in rows {
      let kind: String = row["kind"]
      let target: String = row["food_table"]
      let link: OFFLink
      if let t = FoodTable(rawValue: target), let code: String = row["code"] {
        link = .food(t, code)
      } else if target == "ferment" {
        link = .ferment
      } else {
        link = .skip
      }
      if kind == "category" { out.categories[row["id"]] = link } else { out.ingredients[row["id"]] = link }
    }
    return out
  }

  static func food(_ table: FoodTable, _ row: Row) -> TableFood {
    let c = columns[table]!
    var values: [String: Double] = [:]
    for (column, value) in row where !textColumns.contains(column) {
      if let s = String.fromDatabaseValue(value), let x = Double(s) { values[column] = x }
    }
    return TableFood(
      table: table, code: row[c.id], nameFi: c.fi.flatMap { row[$0] }, nameEn: row["Name EN"] ?? "",
      category: c.category.flatMap { row[$0] }, values: values)
  }
}

extension LocalDatabase {
  /// Daily need per nutrient for the `Check:` line: the app's NNR values
  /// for the profile's sex and age, per-MJ ones by the calorie target.
  /// Empty without a profile: then nothing is checked.
  public func dailyNeeds(now: Date) throws -> [String: Double] {
    try writer.read { db in
      let p = try Readouts.profileBasics(db)
      guard let sex = p.sex, let birth = p.birthDate,
        let values = Nnr.values(sex: sex, age: Energy.ageOn(birth, FoodDay.dayKey(now)))
      else { return [:] }
      let kcal = try Double.fetchOne(db, sql: "SELECT daily_kcal FROM nutrition_targets LIMIT 1")
      return FoodTables.dailyNeeds(values, dailyKcal: kcal)
    }
  }
}
