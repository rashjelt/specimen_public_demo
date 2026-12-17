// Food → Export → Raw data (JSON): every row logged in the range, straight
// from the phone's tables (offline too), so a later analysis has the exact
// inputs. A generic dump per table: column names and values as stored, no
// rounding, timestamps as saved (ISO 8601 with offset), and a column a
// migration adds shows up by itself. Only what's needed to read it is
// resolved (a set's exercise name). Left out: what the app derives or
// downloads (goals, suggestions, Oura and Watch data), the food, product and
// exercise library (each logged item carries its own values), settings and
// photos.
import Foundation
import GRDB
import HealthCore

public enum RawExport {
  enum Window {
    /// A day key column ("2026-11-08"), the range's days inclusive.
    case day(String)
    /// A timestamp column, within the range's food days.
    case time(String)
  }

  struct Child {
    let key: String
    let table: String
    /// The column pointing at the parent's id (dropped in the nested row).
    let parent: String
    var select = "t.*"
    var join = ""
  }

  struct Part {
    let table: String
    let window: Window
    let order: String
    var child: Child?
    /// A phone-only table's boolean columns (MirrorSchema knows the synced ones').
    var booleans: Set<String> = []
  }

  static let parts = [
    Part(
      table: "food_entries", window: .day("day"), order: "t.day, julianday(t.eaten_at), julianday(t.created_at)",
      child: Child(key: "items", table: "food_entry_items", parent: "entry_id")),
    Part(table: "food_day_marks", window: .day("day"), order: "t.day"),
    Part(table: "local_day_marks", window: .day("day"), order: "t.day", booleans: ["food", "substances"]),
    Part(table: "intake_entries", window: .time("taken_at"), order: "julianday(t.taken_at)"),
    Part(table: "intake_routine_skips", window: .day("day"), order: "t.day, julianday(t.created_at)"),
    Part(table: "body_weights", window: .time("measured_at"), order: "julianday(t.measured_at)"),
    Part(table: "blood_pressure_readings", window: .time("measured_at"), order: "julianday(t.measured_at)"),
    Part(
      table: "workout_sessions", window: .time("performed_at"), order: "julianday(t.performed_at)",
      child: Child(
        key: "sets", table: "sets", parent: "session_id", select: "t.*, e.name AS exercise",
        join: "LEFT JOIN exercises e ON e.id = t.exercise_id")),
    Part(table: "nights", window: .day("day"), order: "julianday(t.started_at)"),
  ]

  /// Not data: the owner (one user) and the sync counter.
  static let hidden: Set<String> = ["user_id", "change_xid"]

  public static func fileName(from: String, to: String) -> String { "raw_data_\(from)_\(to).json" }

  static func doc(_ db: Database, from: String, to: String, now: Date) throws -> JSONValue {
    let start = Timestamp.iso(FoodDay.start(of: from))
    let end = Timestamp.iso(FoodDay.start(of: FoodDay.addDays(to, 1)))
    func within(_ w: Window, _ alias: String) -> (String, StatementArguments) {
      switch w {
      case .day(let c): ("\(alias).\(c) >= ? AND \(alias).\(c) <= ?", [from, to])
      case .time(let c): ("julianday(\(alias).\(c)) >= julianday(?) AND julianday(\(alias).\(c)) < julianday(?)", [start, end])
      }
    }
    var fields: [(String, JSONValue)] = [
      ("generated_at", .string(isoString(ms: epochMs(now)))),
      ("range", .object([("from", .string(from)), ("to", .string(to))])),
      // The zone the app's day keys ("day") are in; timestamps carry their own offset.
      ("time_zone", .string(FoodDay.timeZone.identifier)),
    ]
    for part in parts {
      let (cond, args) = within(part.window, "t")
      let rows = try Row.fetchAll(
        db, sql: "SELECT t.* FROM \(part.table) t WHERE \(cond) ORDER BY \(part.order)",
        arguments: args)
      var children: [String: [JSONValue]] = [:]
      if let c = part.child {
        let (inParent, args) = within(part.window, "p")
        let sql = """
          SELECT \(c.select) FROM \(c.table) t \(c.join)
          WHERE t.\(c.parent) IN (SELECT p.id FROM \(part.table) p WHERE \(inParent))
          ORDER BY t.position
          """
        for r in try Row.fetchAll(db, sql: sql, arguments: args) {
          let parent: String = r[c.parent]
          children[parent, default: []].append(object(r, c.table, drop: [c.parent]))
        }
      }
      fields.append(
        (
          part.table,
          .array(
            rows.map { r in
              let o = object(r, part.table, booleans: part.booleans)
              guard let c = part.child, case .object(let f) = o else { return o }
              let id: String = r["id"]
              return .object(f + [(c.key, .array(children[id] ?? []))])
            })
        ))
    }
    return .object(fields)
  }

  /// A row with its columns as stored; booleans and JSON columns as JSON.
  static func object(_ row: Row, _ table: String, drop: Set<String> = [], booleans: Set<String> = []) -> JSONValue {
    let schema = MirrorSchema.table(table)
    return .object(
      row.compactMap { name, v in
        hidden.contains(name) || drop.contains(name)
          ? nil : (name, value(v, booleans.contains(name) ? .boolean : schema?.column(name)?.kind))
      })
  }

  static func value(_ v: DatabaseValue, _ kind: MirrorKind?) -> JSONValue {
    switch v.storage {
    case .null: return .null
    case .int64(let n): return kind == .boolean ? .bool(n != 0) : .number(Double(n))
    case .double(let d): return .number(d)
    case .string(let s):
      guard kind == .json, let any = try? JSONSerialization.jsonObject(with: Data(s.utf8), options: .fragmentsAllowed) else {
        return .string(s)
      }
      return json(any)
    case .blob(let b): return .string(b.base64EncodedString())
    }
  }

  static func json(_ any: Any) -> JSONValue {
    switch any {
    case let s as String: return .string(s)
    case let n as NSNumber: return CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .number(n.doubleValue)
    case let a as [Any]: return .array(a.map(json))
    case let o as [String: Any]: return .object(o.keys.sorted().map { ($0, json(o[$0]!)) })
    default: return .null
    }
  }
}

extension LocalDatabase {
  /// Food → Export → Raw data (JSON): the range's logged rows as stored.
  public func rawExport(from: String, to: String, now: Date = Date()) async throws -> String {
    try await writer.read { try RawExport.doc($0, from: from, to: to, now: now).pretty }
  }
}
