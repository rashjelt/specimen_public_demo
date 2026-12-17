// A synced Postgres table as the phone keeps it in SQLite: the same table
// and column names, the same primary key (docs/architecture.md "Database
// migrations"). The list of tables is kept by hand (MirrorSchema.swift).
import GRDB

/// How a Postgres column is stored in SQLite and read back from JSON.
public enum MirrorKind: Sendable, Equatable {
  /// smallint, integer, bigint → INTEGER.
  case integer
  /// boolean → INTEGER 0/1.
  case boolean
  /// numeric, real, double precision → REAL.
  case real
  /// uuid, text, date, time, timestamptz → TEXT exactly as PostgREST sends it.
  case text
  /// jsonb, json and arrays → TEXT holding the JSON (unknown keys kept).
  case json
}

public struct MirrorColumn: Sendable, Equatable {
  public let name: String
  /// As Postgres prints it (`format_type`), e.g. "numeric(5,2)", "uuid[]".
  public let pgType: String
  public let notNull: Bool

  public init(_ name: String, _ pgType: String, notNull: Bool) {
    self.name = name
    self.pgType = pgType
    self.notNull = notNull
  }

  public var kind: MirrorKind {
    if pgType.hasSuffix("[]") || pgType == "jsonb" || pgType == "json" { return .json }
    switch pgType {
    case "smallint", "integer", "bigint": return .integer
    case "boolean": return .boolean
    case "real", "double precision": return .real
    default: return pgType.hasPrefix("numeric") ? .real : .text
    }
  }

  var sqliteType: String {
    switch kind {
    case .integer, .boolean: "INTEGER"
    case .real: "REAL"
    case .text, .json: "TEXT"
    }
  }
}

public struct MirrorTable: Sendable, Equatable {
  public let name: String
  public let primaryKey: [String]
  public let columns: [MirrorColumn]

  public init(name: String, primaryKey: [String], columns: [MirrorColumn]) {
    self.name = name
    self.primaryKey = primaryKey
    self.columns = columns
  }

  var insertSQL: String {
    let names = columns.map(\.name.quotedDatabaseIdentifier).joined(separator: ", ")
    let marks = Array(repeating: "?", count: columns.count).joined(separator: ", ")
    return "INSERT INTO \(name.quotedDatabaseIdentifier) (\(names)) VALUES (\(marks))"
  }

  /// The row as the server has it now, replacing the phone's copy.
  var upsertSQL: String {
    insertSQL.replacingOccurrences(of: "INSERT", with: "INSERT OR REPLACE")
  }

  /// Deletes one row by its primary key's values, in key order.
  var deleteSQL: String {
    let match = primaryKey.map { "\($0.quotedDatabaseIdentifier) = ?" }.joined(separator: " AND ")
    return "DELETE FROM \(name.quotedDatabaseIdentifier) WHERE \(match)"
  }

  func column(_ name: String) -> MirrorColumn? {
    columns.first { $0.name == name }
  }

  /// The primary key's values out of a whole row (column order).
  func key(of values: [DatabaseValue]) -> [DatabaseValue] {
    primaryKey.map { name in values[columns.firstIndex { $0.name == name }!] }
  }
}

extension MirrorSchema {
  public static func table(_ name: String) -> MirrorTable? {
    tables.first { $0.name == name }
  }
}
