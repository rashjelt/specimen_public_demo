// Pasted label text (Micros.swift has the catalogue): each line read as a
// main value, energy or a nutrient. Checked by FoodFixtureTests.
// JavaScript's \w is ASCII-only, so the patterns spell it out as [A-Za-z0-9_].
import Foundation

extension Micros {
  // MARK: Pasted labels

  private static let ltLine = Pattern(
    "^(.+?)(?:\\s*[:=]\\s*|\\s+)[<≤]\\s*(\\d+(?:[.,]\\d+)?)\\s*(g|mg|µg|μg|mcg|ug)?\\b", ci: true)
  private static let amountLine = Pattern(
    "^(.+?)(?:\\s*[:=]\\s*|\\s+)(\\d+(?:[.,]\\d+)?)\\s*(g|mg|µg|μg|mcg|ug|iu|ky)?\\s*(?:(?:RAE|RE|NE|DFE|[αa]-?TE|TE)\\b)?\\s*(?:\\d+(?:[.,]\\d+)?\\s*%.*)?\\s*(?:\\(.*\\))?(?:\\s+[<~]?\\d+(?:[.,]\\d+)?\\s*(?:g|mg|µg|μg|mcg|ug|iu|ky)?)*\\s*\\**$",
    ci: true)
  private static let trailingDash = Pattern("[-–:]\\s*$")
  private static let amountInName = Pattern("\\d\\s*(g|mg|µg|μg|mcg|ug|kcal|kj)\\b", ci: true)

  static func jsNumber(_ s: String) -> Double {
    var t = s
    if let i = t.firstIndex(of: ",") { t.replaceSubrange(i...i, with: ".") }
    return Double(t) ?? .nan
  }

  static func labelLine(_ line: String) -> (name: String, amount: Double, unit: String)? {
    if let lt = ltLine.groups(line) {
      return (trailingDash.replace(lt[1]!, "").trimmingCharacters(in: .whitespacesAndNewlines), 0, lt[3] ?? "")
    }
    guard let m = amountLine.groups(line) else { return nil }
    let name = trailingDash.replace(m[1]!, "").trimmingCharacters(in: .whitespacesAndNewlines)
    if amountInName.test(name) { return nil }
    return (name, jsNumber(m[2]!), m[3] ?? "")
  }

  static let macroByName: [String: MacroKey] = {
    let names: [(MacroKey, [String])] = [
      (.protein, ["protein", "proteins", "proteiini"]),
      (.carbs, ["carbohydrate", "carbohydrates", "carbs", "total carbohydrate", "hiilihydraatti", "hiilihydraatit"]),
      (.fat, ["fat", "total fat", "fats", "rasva", "rasvat"]),
      (.fiber, ["fiber", "fibre", "dietary fiber", "dietary fibre", "ravintokuitu", "kuitu"]),
    ]
    var m: [String: MacroKey] = [:]
    for (k, ns) in names { for n in ns { m[norm(n)] = k } }
    return m
  }()

  private static let energyPair = Pattern(
    "(kj|kcal)\\s*/\\s*(kj|kcal)\\D*?(\\d+(?:[.,]\\d+)?)\\s*/\\s*(\\d+(?:[.,]\\d+)?)", ci: true)
  private static let kcalRe = Pattern("(\\d+(?:[.,]\\d+)?)\\s*kcal\\b", ci: true)
  private static let kjRe = Pattern("(\\d+(?:[.,]\\d+)?)\\s*kj\\b", ci: true)
  private static let caloriesRe = Pattern("^calories\\s*:?\\s*(\\d+(?:[.,]\\d+)?)\\s*$", ci: true)

  static func energyKcal(_ line: String) -> (kcal: Double, exact: Bool)? {
    if let p = energyPair.groups(line) {
      return (jsNumber(p[1]!.lowercased() == "kcal" ? p[3]! : p[4]!), true)
    }
    if let k = kcalRe.groups(line) { return (jsNumber(k[1]!), true) }
    if let k = kjRe.groups(line) { return (jsRound(jsNumber(k[1]!) / NutrientGaps.kjPerKcal), false) }
    if let c = caloriesRe.groups(line) { return (jsNumber(c[1]!), true) }
    return nil
  }

  private static let headingDash = Pattern("^[^\\d]+\\s[-–]$")
  private static let headingWord = Pattern(
    "^(per|kohden|typical|keskimäär|nutrition|ravintoarvo|ravintosisältö|ravintoaine)", ci: true)
  private static let heading100 = Pattern("^100\\s*(g|ml)\\b", ci: true)

  static func isHeading(_ line: String) -> Bool {
    headingDash.test(line) || headingWord.test(line) || heading100.test(line)
  }

  private static let lineSplit = Pattern("\\r?\\n|;")

  /// A pasted label: main values to `macros`, everything else to `micros`.
  /// A line without a unit is read only as grams (main values, sugars, the
  /// fats, salt); a nutrient listed twice isn't summed: both lines stay.
  public static func parseLabelText(_ text: String) -> ParsedLabel {
    var out = ParsedLabel(macros: [:], macroLines: [], micros: [], skipped: [], twice: [])
    var lines: [(line: String, micro: Micro?)] = []
    var kcalExact = false
    let sep = "\u{1}"
    for raw in lineSplit.replace(text, sep).components(separatedBy: sep) {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if line.isEmpty || isHeading(line) { continue }
      if let e = energyKcal(line) {
        if e.exact || !kcalExact { out.macros[.kcal] = e.kcal }
        kcalExact = kcalExact || e.exact
        out.macroLines.append(line)
        continue
      }
      let l = labelLine(line)
      if let l, l.unit == "" || l.unit.lowercased() == "g",
        let macro = candidates(l.name).compactMap({ macroByName[$0] }).first
      {
        out.macros[macro] = l.amount
        out.macroLines.append(line)
        continue
      }
      // Without a unit only grams, never a guessed mg or µg ("Lutein 5").
      let micro = l.flatMap { l in make(l.name, l.amount, l.unit).flatMap { l.unit.isEmpty && $0.unit != "g" ? nil : $0 } }
      lines.append((line, micro))
    }
    var count: [String: Int] = [:]
    for m in lines.compactMap(\.micro) { count[sameNutrient(m), default: 0] += 1 }
    for (line, micro) in lines {
      if let micro, count[sameNutrient(micro)] == 1 {
        out.micros.append(micro)
      } else {
        out.skipped.append(line)
        if micro != nil { out.twice.append(line) }
      }
    }
    out.micros = merge(saltToSodium(out.micros))
    return out
  }

  /// Supplement labels: macro lines are skipped.
  public static func parseMicroText(_ text: String) -> (micros: [Micro], skipped: [String], twice: [String]) {
    let r = parseLabelText(text)
    return (r.micros, r.macroLines + r.skipped, r.twice)
  }
}
