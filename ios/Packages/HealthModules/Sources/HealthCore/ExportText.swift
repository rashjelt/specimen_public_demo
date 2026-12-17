// toJson, toCsv and presetRange, with the JavaScript rules the export's
// format was made with: JSON.stringify(doc, null, 2) with keys in insertion order,
// Number.prototype.toPrecision(4), and V8's sort for a meal list.
import Foundation

/// A JSON tree whose objects keep their keys' order (Swift dictionaries don't).
public indirect enum JSONValue: Sendable, Equatable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([JSONValue])
  case object([(String, JSONValue)])

  static func num(_ x: Double?) -> JSONValue { x.map(JSONValue.number) ?? .null }
  static func str(_ s: String?) -> JSONValue { s.map(JSONValue.string) ?? .null }

  public static func == (a: JSONValue, b: JSONValue) -> Bool { a.pretty == b.pretty }

  /// JSON.stringify(value, null, 2).
  public var pretty: String {
    var out = ""
    write(&out, indent: "")
    return out
  }

  private func write(_ out: inout String, indent: String) {
    switch self {
    case .null: out += "null"
    case .bool(let b): out += b ? "true" : "false"
    case .number(let x): out += x.isFinite ? jsString(x) : "null"
    case .string(let s): out += Self.quote(s)
    case .array(let list):
      if list.isEmpty {
        out += "[]"
        return
      }
      let inner = indent + "  "
      out += "[\n"
      for (i, v) in list.enumerated() {
        out += inner
        v.write(&out, indent: inner)
        out += i == list.count - 1 ? "\n" : ",\n"
      }
      out += indent + "]"
    case .object(let fields):
      if fields.isEmpty {
        out += "{}"
        return
      }
      let inner = indent + "  "
      out += "{\n"
      for (i, (k, v)) in fields.enumerated() {
        out += inner + Self.quote(k) + ": "
        v.write(&out, indent: inner)
        out += i == fields.count - 1 ? "\n" : ",\n"
      }
      out += indent + "}"
    }
  }

  /// JSON.stringify's string quoting.
  static func quote(_ s: String) -> String {
    var out = "\""
    for u in s.unicodeScalars {
      switch u {
      case "\"": out += "\\\""
      case "\\": out += "\\\\"
      case "\u{08}": out += "\\b"
      case "\u{0C}": out += "\\f"
      case "\n": out += "\\n"
      case "\r": out += "\\r"
      case "\t": out += "\\t"
      default:
        if u.value < 0x20 {
          out += String(format: "\\u%04x", u.value)
        } else {
          out.unicodeScalars.append(u)
        }
      }
    }
    return out + "\""
  }
}

extension Export {
  /// Number(x.toPrecision(4)): 4 significant digits from x's exact binary
  /// value, a tie going to the larger magnitude, so tiny amounts (0.5 g of
  /// pepper) don't round to 0.
  public static func sig(_ x: Double) -> Double {
    guard x != 0, x.isFinite else { return x == 0 ? 0 : x }
    // 40 more digits than kept: enough to tell a tie from a near-tie.
    let s = String(format: "%.43e", abs(x))
    let parts = s.split(separator: "e")
    let digits = parts[0].replacingOccurrences(of: ".", with: "").map { Int($0.asciiValue! - 48) }
    var exponent = Int(parts[1])!
    var kept = Array(digits.prefix(4))
    if digits[4] >= 5 {
      var i = 3
      while i >= 0 {
        if kept[i] == 9 {
          kept[i] = 0
          i -= 1
        } else {
          kept[i] += 1
          break
        }
      }
      if i < 0 {
        kept = [1, 0, 0, 0]
        exponent += 1
      }
    }
    let text = "\(kept[0]).\(kept[1])\(kept[2])\(kept[3])e\(exponent)"
    return (x < 0 ? -1 : 1) * Double(text)!
  }

  /// Array.prototype.sort as V8 runs it on a short list (under 64: one run,
  /// then binary insertion), so a comparator that isn't a total order (the
  /// export's meal order) gives the same order.
  static func jsSort<T>(_ list: [T], _ compare: (T, T) -> Double) -> [T] {
    var a = list
    let n = a.count
    if n < 2 { return a }
    if n >= 64 {
      return a.enumerated().sorted { x, y in
        let c = compare(x.element, y.element)
        return c < 0 || (!(c > 0) && x.offset < y.offset)
      }.map(\.element)
    }
    // CountAndMakeRun.
    var run = 2
    let descending = compare(a[1], a[0]) < 0
    var previous = a[1]
    var i = 2
    while i < n {
      let order = compare(a[i], previous)
      if descending ? !(order < 0) : order < 0 { break }
      previous = a[i]
      run += 1
      i += 1
    }
    if descending { a[0..<run].reverse() }
    // BinaryInsertionSort from the end of the run.
    var start = run
    while start < n {
      let pivot = a[start]
      var left = 0
      var right = start
      while left < right {
        let mid = left + ((right - left) >> 1)
        if compare(pivot, a[mid]) < 0 { right = mid } else { left = mid + 1 }
      }
      var p = start
      while p > left {
        a[p] = a[p - 1]
        p -= 1
      }
      a[left] = pivot
      start += 1
    }
    return a
  }

  public static func json(_ doc: ExportDoc) -> String { doc.json.pretty }

  public enum CsvLevel: String, Sendable, CaseIterable {
    case ingredient, meal, day
  }

  static func csvCell(_ v: String?) -> String {
    guard let s = v else { return "" }
    return s.contains(where: { $0 == "\"" || $0 == "," || $0 == "\n" }) ? "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" : s
  }

  /// Every micronutrient column in the export, catalogue order first.
  static func microColumns(_ doc: ExportDoc) -> [String] {
    var seen: [String: Int] = [:]
    var keys: [String] = []
    let visit = { (pairs: [(String, Double)]) in
      for (k, _) in pairs where seen[k] == nil {
        seen[k] = seen.count
        keys.append(k)
      }
    }
    for d in doc.days {
      visit(d.totals.micros)
      for m in d.meals { for i in m.ingredients { visit(i.values.micros) } }
    }
    let order = { (c: String) in catalogueColumns[c] ?? 1000 + (seen[c] ?? 0) }
    return keys.enumerated().sorted { x, y in
      let (a, b) = (order(x.element), order(y.element))
      return a != b ? a < b : x.offset < y.offset
    }.map(\.element)
  }

  public static func csv(_ doc: ExportDoc, _ level: CsvLevel) -> String {
    let micros = microColumns(doc)
    let base = ["date", "weekday", "first_meal", "last_meal", "eating_window_min"]
    let mealCols = level == .day ? [] : ["meal_time", "meal"]
    let ingCols = level == .ingredient ? ["ingredient", "amount", "unit"] : []
    let header = base + mealCols + ingCols + ["kcal", "protein_g", "carbs_g", "fat_g", "fiber_g"] + micros
    let num = { (x: Double?) in x.map(jsString) }

    func row(_ d: ExportDoc.Day, _ v: ExportDoc.Values, _ extra: [String?]) -> String {
      let byKey = Dictionary(v.micros, uniquingKeysWith: { _, b in b })
      let cells: [String?] =
        [d.date, d.weekday, d.firstMeal, d.lastMeal, num(d.eatingWindowMin)] + extra
        + [num(v.kcal), num(v.protein), num(v.carbs), num(v.fat), num(v.fiber)] + micros.map { num(byKey[$0]) }
      return cells.map(csvCell).joined(separator: ",")
    }

    var lines = [header.joined(separator: ",")]
    for d in doc.days {
      if level == .day {
        lines.append(row(d, d.totals, []))
        continue
      }
      for m in d.meals {
        if level == .meal {
          lines.append(row(d, m.totals, [m.time, m.name]))
          continue
        }
        for i in m.ingredients { lines.append(row(d, i.values, [m.time, m.name, i.name, jsString(i.amount), i.unit])) }
      }
    }
    return lines.joined(separator: "\n") + "\n"
  }

  public enum Preset: String, Sendable, CaseIterable {
    case today, yesterday
    case thisWeek = "this_week"
    case lastWeek = "last_week"
    case last7 = "last_7"
    case thisMonth = "this_month"
    case lastMonth = "last_month"
    case last30 = "last_30"

    public var label: String {
      switch self {
      case .today: "Today"
      case .yesterday: "Yesterday"
      case .thisWeek: "This week"
      case .lastWeek: "Last week"
      case .last7: "Last 7 days"
      case .thisMonth: "This month"
      case .lastMonth: "Last month"
      case .last30: "Last 30 days"
      }
    }
  }

  /// Common ranges ending today (inclusive), Monday-start weeks.
  public static func presetRange(_ preset: Preset, today: String) -> (from: String, to: String) {
    let dow = (((WeightTrend.daysBetween("1970-01-04", today) % 7) + 7) % 7 + 6) % 7
    let monday = FoodDay.addDays(today, -dow)
    let monthStart = "\(today.prefix(7))-01"
    switch preset {
    case .today: return (today, today)
    case .yesterday: return (FoodDay.addDays(today, -1), FoodDay.addDays(today, -1))
    case .thisWeek: return (monday, today)
    case .lastWeek: return (FoodDay.addDays(monday, -7), FoodDay.addDays(monday, -1))
    case .last7: return (FoodDay.addDays(today, -6), today)
    case .thisMonth: return (monthStart, today)
    case .lastMonth:
      let prevEnd = FoodDay.addDays(monthStart, -1)
      return ("\(prevEnd.prefix(7))-01", prevEnd)
    case .last30: return (FoodDay.addDays(today, -29), today)
    }
  }

  /// The share sheet's file name.
  public static func fileName(from: String, to: String, csv level: CsvLevel?) -> String {
    "nutrition_\(from)_\(to)\(level.map { "_per-\($0.rawValue)" } ?? "").\(level == nil ? "json" : "csv")"
  }
}
