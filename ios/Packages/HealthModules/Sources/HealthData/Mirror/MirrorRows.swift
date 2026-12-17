// PostgREST JSON rows → SQLite values for a mirror table.
import Foundation
import GRDB

public enum MirrorRowError: Error, CustomStringConvertible {
  case notAnArray(table: String)
  case badValue(table: String, column: String, value: String)

  public var description: String {
    switch self {
    case .notAnArray(let table): "\(table): the server didn't answer with a list of rows"
    case .badValue(let table, let column, let value): "\(table).\(column): unexpected value \(value)"
    }
  }
}

public enum MirrorRows {
  /// Decodes a PostgREST response body (a JSON array of objects) into one
  /// value per column, in the table's column order. Columns the server has
  /// and this build doesn't know are ignored; columns it lacks become NULL.
  public static func decode(_ data: Data, table: MirrorTable) throws -> [[DatabaseValue]] {
    guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
      throw MirrorRowError.notAnArray(table: table.name)
    }
    return try rows.map { try row($0, table: table) }
  }

  /// One JSON object (a row as PostgREST or sync_pull sends it) → values in
  /// the table's column order.
  public static func row(_ row: [String: Any], table: MirrorTable) throws -> [DatabaseValue] {
    try table.columns.map { column in try value(row[column.name], column, table: table.name) }
  }

  static func value(_ json: Any?, _ column: MirrorColumn, table: String) throws -> DatabaseValue {
    guard let json, !(json is NSNull) else { return .null }
    let bad = MirrorRowError.badValue(table: table, column: column.name, value: String(describing: json))
    switch column.kind {
    case .integer:
      guard let n = json as? NSNumber, !isBool(n) else { throw bad }
      return n.int64Value.databaseValue
    case .boolean:
      guard let n = json as? NSNumber, isBool(n) else { throw bad }
      return n.boolValue.databaseValue
    case .real:
      // PostgREST sends numeric as a JSON number (or, if configured, a string).
      if let n = json as? NSNumber, !isBool(n) { return n.doubleValue.databaseValue }
      if let s = json as? String, let d = Double(s) { return d.databaseValue }
      throw bad
    case .text:
      guard let s = json as? String else { throw bad }
      return s.databaseValue
    case .json:
      let data = try JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed, .sortedKeys])
      return String(decoding: data, as: UTF8.self).databaseValue
    }
  }

  private static func isBool(_ n: NSNumber) -> Bool {
    CFGetTypeID(n) == CFBooleanGetTypeID()
  }
}
