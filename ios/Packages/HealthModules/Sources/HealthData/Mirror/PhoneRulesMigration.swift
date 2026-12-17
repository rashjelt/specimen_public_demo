// Local-first plan step 3, "Saves stay on the phone": one migration, run
// once, after which the phone's database is where saves are made and kept.
//
// 1. Saves still in the outbox are undone as Discard did (each held row back
//    to the server's copy) and their lines kept for the one-time Not saved
//    card (`UndoneSaves`).
// 2. The outbox tables and the download counts go.
// 3. Every table with server rules is rebuilt with them (MirrorRules.swift:
//    the server's checks, foreign keys and unique keys). Rows are copied
//    as they are: one that breaks a check stops the migration, the database
//    stays as it was (with its pre-change copy) and the app opens on the
//    failed-change message. GRDB checks the foreign keys before the commit.
// 4. The label history tables and the server's five triggers.
//
// Frozen like every registered migration: never edit it, add a new one.
import Foundation
import GRDB
import HealthCore

enum PhoneRulesMigration {
  static let identifier = "3 saves stay on the phone"

  static func register(in m: inout DatabaseMigrator) {
    m.registerMigration(identifier) { db in try run(db) }
  }

  static func run(_ db: Database) throws {
    try undoUnsent(db)
    for table in ["local_server_copies", "local_outbox_rows", "local_outbox", "local_downloads"] {
      try db.execute(sql: "DROP TABLE IF EXISTS \(table)")
    }
    for rules in MirrorRules.tables { try rebuild(db, rules) }
    for sql in MirrorRules.historyTables { try db.execute(sql: sql) }
    // The server's two indexes on them.
    try db.execute(sql: "CREATE INDEX foods_history_food ON foods_history (user_id, food_id, replaced_at)")
    try db.execute(
      sql: "CREATE INDEX intake_products_history_product ON intake_products_history (user_id, product_id, replaced_at)")
    for sql in MirrorRules.triggers { try db.execute(sql: sql) }
  }

  // MARK: - Unsent saves

  /// Discard for everything left: each held row back to the server's copy
  /// (none on the server: the row goes), the lines kept for the card.
  static func undoUnsent(_ db: Database) throws {
    guard try db.tableExists("local_outbox") else { return }
    let lines = try Row.fetchAll(db, sql: "SELECT kind, args FROM local_outbox ORDER BY position").map { r in
      UndoneSaves.line(kind: r["kind"], args: r["args"])
    }
    if try db.tableExists("local_server_copies") {
      for r in try Row.fetchAll(db, sql: "SELECT table_name, row_key, row FROM local_server_copies") {
        guard let table = MirrorSchema.table(r["table_name"]) else { continue }
        if let text: String = r["row"] {
          try db.execute(sql: table.upsertSQL, arguments: StatementArguments(try RowCodec.decode(text)))
        } else {
          try db.execute(sql: table.deleteSQL, arguments: StatementArguments(try RowCodec.decode(r["row_key"])))
        }
      }
    }
    try UndoneSaves.store(lines, in: db)
  }

  // MARK: - Rebuild

  /// SQLite can't add a check or a foreign key to a table: a new table with
  /// the same columns (types, NOT NULL, defaults) and the rules, the rows
  /// copied, the old one dropped and the new one renamed. Its indexes come
  /// back, then the rules' unique keys.
  static func rebuild(_ db: Database, _ rules: MirrorRules.Rules) throws {
    let name = rules.table
    let info = try Row.fetchAll(db, sql: "PRAGMA table_info(\(name.quotedDatabaseIdentifier))")
    guard !info.isEmpty else { throw DatabaseError(message: "the phone has no table \(name)") }
    let columns: [String] = info.map { $0["name"] }
    let key = info.filter { ($0["pk"] as Int) > 0 }.sorted { ($0["pk"] as Int) < ($1["pk"] as Int) }
      .map { ($0["name"] as String).quotedDatabaseIdentifier }
    var parts = info.map { c -> String in
      var column = "\((c["name"] as String).quotedDatabaseIdentifier) \(c["type"] as String)"
      if c["notnull"] as Bool { column += " NOT NULL" }
      if let value: String = c["dflt_value"] { column += " DEFAULT \(value)" }
      return column
    }
    parts.append("PRIMARY KEY (\(key.joined(separator: ", ")))")
    parts += rules.checks.map { "CHECK (\($0))" }
    parts += rules.foreignKeys
    let indexes = try String.fetchAll(
      db, sql: "SELECT sql FROM sqlite_master WHERE type = 'index' AND tbl_name = ? AND sql IS NOT NULL", arguments: [name])

    let rebuilt = "\(name)_rebuilt"
    let list = columns.map(\.quotedDatabaseIdentifier).joined(separator: ", ")
    try db.execute(sql: "CREATE TABLE \(rebuilt.quotedDatabaseIdentifier) (\(parts.joined(separator: ", ")))")
    do {
      try db.execute(
        sql: "INSERT INTO \(rebuilt.quotedDatabaseIdentifier) (\(list)) SELECT \(list) FROM \(name.quotedDatabaseIdentifier)")
    } catch let error as DatabaseError {
      throw DatabaseError(resultCode: error.resultCode, message: "\(name): \(error.message ?? "a row breaks a rule")")
    }
    try db.execute(sql: "DROP TABLE \(name.quotedDatabaseIdentifier)")
    try db.execute(sql: "ALTER TABLE \(rebuilt.quotedDatabaseIdentifier) RENAME TO \(name.quotedDatabaseIdentifier)")
    for sql in indexes + rules.unique { try db.execute(sql: sql) }
  }
}

/// SQLite values ↔ JSON text: how the outbox stored row keys and the
/// server's copies (read once by the migration above).
enum RowCodec {
  static func encode(_ values: [DatabaseValue]) -> String {
    let json: [Any] = values.map { v in
      switch v.storage {
      case .null: NSNull()
      case .int64(let n): NSNumber(value: n)
      case .double(let d): NSNumber(value: d)
      case .string(let s): s
      case .blob(let b): b.base64EncodedString()
      }
    }
    let data = try! JSONSerialization.data(withJSONObject: json, options: [.withoutEscapingSlashes])
    return String(decoding: data, as: UTF8.self)
  }

  static func decode(_ text: String) throws -> [DatabaseValue] {
    guard let list = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [Any] else {
      throw DatabaseError(message: "a stored row isn't a list")
    }
    return list.map { v in
      if v is NSNull { return .null }
      if let s = v as? String { return s.databaseValue }
      let n = v as! NSNumber
      return CFNumberIsFloatType(n) ? n.doubleValue.databaseValue : n.int64Value.databaseValue
    }
  }
}
