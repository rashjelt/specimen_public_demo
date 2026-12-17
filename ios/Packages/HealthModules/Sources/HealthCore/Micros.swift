// Micronutrients and the other optional label lines: the
// catalogue (English and Finnish names) and units; pasted label text in
// MicroLabels.swift; merging, combined lines, where a day's nutrient came
// from and the classes for long lists in MicroSums.swift. Checked by
// FoodFixtureTests. JavaScript's \w is ASCII-only, so the patterns spell it
// out as [A-Za-z0-9_].
import Foundation

/// One nutrient amount per 100 g / 100 ml (or absolute, after scaling).
public struct Micro: Sendable, Equatable, Codable, Hashable {
  public var key: String
  public var name: String
  public var unit: String
  public var amount: Double
  /// Where an ingredient's value came from (Food plan step 2a, 2026-11-13):
  /// "entered" (typed or pasted in the form) or a table food, "fineli:11005"
  /// (`FoodTables`). Nil on values saved before, and on worked-out amounts.
  /// Optional and left out of the JSON when nil, so nothing saved or pinned
  /// by the fixtures changes.
  public var source: String?

  public init(key: String, name: String, unit: String, amount: Double, source: String? = nil) {
    self.key = key
    self.name = name
    self.unit = unit
    self.amount = amount
    self.source = source
  }
}

public struct MicroDef: Sendable, Equatable {
  public let key: String
  public let name: String
  public let unit: String
  public let aliases: [String]
}

/// A day's nutrient with where it came from.
public struct MicroWithSources: Sendable, Equatable {
  public struct Source: Sendable, Equatable {
    public let name: String
    public let amount: Double
    public let share: Double
  }
  public let micro: Micro
  public let sources: [Source]
}

public enum MicroGroup: String, Sendable, CaseIterable {
  case fats, amino, vitamins, minerals, other

  public var label: String {
    switch self {
    case .fats: "Fats"
    case .amino: "Amino acids"
    case .vitamins: "Vitamins"
    case .minerals: "Minerals"
    case .other: "Other"
    }
  }
}

/// The main label values a pasted label can fill.
public enum MacroKey: String, Sendable, CaseIterable {
  case kcal, protein, carbs, fat, fiber
}

public struct ParsedLabel: Sendable, Equatable {
  public var macros: [MacroKey: Double]
  public var macroLines: [String]
  public var micros: [Micro]
  /// Lines left to fix: unreadable, or a nutrient listed twice.
  public var skipped: [String]
  /// The lines in `skipped` that list a nutrient twice.
  public var twice: [String]
}

public enum Micros {
  private static func d(_ key: String, _ name: String, _ unit: String, _ aliases: [String] = []) -> MicroDef {
    MicroDef(key: key, name: name, unit: unit, aliases: aliases)
  }

  /// Order = display order.
  public static let defs: [MicroDef] = [
    d("saturated_fat", "Saturated fat", "g", ["saturates", "of which saturates", "saturated fatty acids", "tyydyttyneet", "tyydyttyneitä", "joista tyydyttyneitä", "tyydyttyneet rasvahapot", "tyydyttyneet rasvat", "tyydyttyneitä rasvoja", "tyydyttynyt rasva"]),
    d("mufa", "Monounsaturated fat", "g", ["monounsaturates", "monounsaturated fatty acids", "kertatyydyttymättömät", "kertatyydyttymättömiä", "kertatyydyttymättömät rasvahapot", "kertatyydyttymättömät rasvat", "kertatyydyttymättömiä rasvoja"]),
    d("pufa", "Polyunsaturated fat", "g", ["polyunsaturates", "polyunsaturated fatty acids", "monityydyttymättömät", "monityydyttymättömiä", "monityydyttymättömät rasvahapot", "monityydyttymättömät rasvat", "monityydyttymättömiä rasvoja"]),
    d("trans_fat", "Trans fat", "g", ["trans fats", "trans fatty acids", "trans", "transrasva", "transrasvat", "transrasvoja", "transrasvahapot", "transrasvahappoja", "transrasvahappo"]),
    d("sugars", "Sugars", "g", ["of which sugars", "sugar", "sokeri", "sokerit", "joista sokereita", "sokereita"]),
    d("starch", "Starch", "g", ["starches", "tärkkelys", "tärkkelystä", "tärkkelykset"]),
    d("salt", "Salt", "g", ["suola"]),
    d("sodium", "Sodium", "mg", ["na", "natrium"]),
    d("vitamin_a", "Vitamin A", "µg", ["a-vitamiini", "vit a", "retinol", "retinoli"]),
    d("vitamin_d", "Vitamin D", "µg", ["d-vitamiini", "vit d", "d3", "vitamin d3", "d3-vitamiini", "d2", "vitamin d2"]),
    d("vitamin_e", "Vitamin E", "mg", ["e-vitamiini", "vit e", "tokoferoli"]),
    d("vitamin_k", "Vitamin K", "µg", ["k-vitamiini", "vit k", "k1", "vitamin k1", "phylloquinone", "fyllokinoni"]),
    d("vitamin_c", "Vitamin C", "mg", ["c-vitamiini", "vit c", "ascorbic acid", "askorbiinihappo"]),
    d("thiamin", "Thiamin (B1)", "mg", ["thiamine", "b1", "vitamin b1", "tiamiini", "b1-vitamiini"]),
    d("riboflavin", "Riboflavin (B2)", "mg", ["b2", "vitamin b2", "riboflaviini", "b2-vitamiini"]),
    d("niacin", "Niacin (B3)", "mg", ["b3", "vitamin b3", "niasiini", "b3-vitamiini"]),
    d("pantothenic_acid", "Pantothenic acid (B5)", "mg", ["b5", "vitamin b5", "pantoteenihappo", "b5-vitamiini"]),
    d("vitamin_b6", "Vitamin B6", "mg", ["b6", "b6-vitamiini", "pyridoksiini"]),
    d("biotin", "Biotin (B7)", "µg", ["b7", "biotiini", "b7-vitamiini"]),
    // Methylfolate counts 1 : 1 as folate, and toward the supplement upper
    // level, which EFSA sets for folic acid and L-5-MTHF salts together.
    d(
      "folate", "Folate (B9)", "µg",
      [
        "folic acid", "b9", "folaatti", "foolihappo", "b9-vitamiini", "l-methylfolate", "methylfolate", "l-5-mthf",
        "5-mthf", "levomefolate", "levomefolic acid", "metyylifolaatti",
      ]),
    d("vitamin_b12", "Vitamin B12", "µg", ["b12", "b12-vitamiini", "cobalamin", "kobalamiini"]),
    d("potassium", "Potassium", "mg", ["k", "kalium"]),
    d("chloride", "Chloride", "mg", ["kloridi"]),
    d("calcium", "Calcium", "mg", ["ca", "kalsium"]),
    d("phosphorus", "Phosphorus", "mg", ["p", "fosfori"]),
    d("magnesium", "Magnesium", "mg", ["mg"]),
    d("iron", "Iron", "mg", ["fe", "rauta"]),
    d("zinc", "Zinc", "mg", ["zn", "sinkki"]),
    d("copper", "Copper", "mg", ["cu", "kupari"]),
    d("manganese", "Manganese", "mg", ["mn", "mangaani"]),
    d("fluoride", "Fluoride", "mg", ["fluori", "fluoridi"]),
    d("selenium", "Selenium", "µg", ["se", "seleeni"]),
    d("chromium", "Chromium", "µg", ["cr", "kromi"]),
    d("molybdenum", "Molybdenum", "µg", ["mo", "molybdeeni"]),
    d("iodine", "Iodine", "µg", ["i", "jodi"]),
    d("omega3", "Omega-3", "g", ["omega 3", "omega-3 fatty acids", "omega-3-rasvahapot", "omega-3-rasvahappoja"]),
    d("cholesterol", "Cholesterol", "mg", ["kolesteroli"]),
    d("caffeine", "Caffeine", "mg", ["kofeiini"]),
    d("nicotine", "Nicotine", "mg", ["nikotiini"]),
  ]

  // MARK: Regex helpers

  final class Pattern: @unchecked Sendable {
    let re: NSRegularExpression
    init(_ p: String, ci: Bool = false) { re = try! NSRegularExpression(pattern: p, options: ci ? [.caseInsensitive] : []) }

    func groups(_ s: String) -> [String?]? {
      guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
      return (0..<m.numberOfRanges).map { i in
        let r = m.range(at: i)
        return r.location == NSNotFound ? nil : Range(r, in: s).map { String(s[$0]) }
      }
    }

    func test(_ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    func replace(_ s: String, _ t: String) -> String {
      re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }
  }

  private static let dotsColons = Pattern("[.:]")
  private static let dashes = Pattern("[-–]")
  private static let spaces = Pattern("\\s+")

  /// Lower case, no "." or ":", hyphens as spaces.
  static func norm(_ s: String) -> String {
    spaces.replace(dashes.replace(dotsColons.replace(s.lowercased(), ""), " "), " ").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static let bracketSuffix = Pattern("\\s*\\(.*\\)")

  static let byName: [String: MicroDef] = {
    var m: [String: MicroDef] = [:]
    for def in defs {
      for n in [def.key, def.name] + def.aliases { m[norm(n)] = def }
      m[norm(bracketSuffix.replace(def.name, ""))] = def
    }
    return m
  }()

  static let fiEn: [String: String] = {
    let pairs: [(String, String)] = [
      ("beetakaroteeni", "Beta-carotene"), ("luteiini", "Lutein"), ("lykopeeni", "Lycopene"), ("koliini", "Choline"),
      ("kreatiini", "Creatine"), ("tauriini", "Taurine"), ("inositoli", "Inositol"), ("karnitiini", "Carnitine"),
      ("l karnitiini", "L-carnitine"), ("omega 6", "Omega-6"), ("omega 6 rasvahapot", "Omega-6"), ("omega 9", "Omega-9"),
      ("linolihappo", "Linoleic acid"), ("alfalinoleenihappo", "Alpha-linolenic acid"),
      ("alfa linoleenihappo", "Alpha-linolenic acid"), ("kasvisterolit", "Plant sterols"),
      ("kasvistanolit", "Plant stanols"), ("laktoosi", "Lactose"), ("polyolit", "Polyols"), ("glukoosi", "Glucose"),
      ("fruktoosi", "Fructose"), ("sakkaroosi", "Sucrose"), ("maltoosi", "Maltose"), ("galaktoosi", "Galactose"),
      ("lisätty sokeri", "Added sugar"), ("lisätyt sokerit", "Added sugars"), ("boori", "Boron"), ("pii", "Silicon"),
      ("nikkeli", "Nickel"), ("vanadiini", "Vanadium"),
    ]
    var m: [String: String] = [:]
    for (fi, en) in pairs { m[norm(fi)] = en }
    return m
  }()

  private static let labelPrefix = Pattern("^(of which|joista|josta|which|total|kokonais)\\s+")
  private static let bracketed = Pattern("^(.*?)\\s*\\((.*)\\)\\s*$")
  private static let vitaminStart = Pattern("^vitamin ")
  private static let vitamiini = Pattern("^vitamiini ([A-Za-z0-9_]+)$")
  private static let partitiveIa = Pattern("i[aä]$")
  private static let partitiveA = Pattern("[aä]$")
  private static let vitaminShort = Pattern("^vitamin ([a-z]\\d+)$")

  /// Spellings to try for a name.
  static func candidates(_ name: String) -> [String] {
    let n = norm(name)
    var out = [n]
    let bare = labelPrefix.replace(n, "")
    if bare != n && bare != "" { out.append(bare) }
    if let b = bracketed.groups(n) {
      out.append(b[1] ?? "")
      if let inner = b[2], vitaminStart.test(inner) { out.append(inner) }
    }
    for c in out { if let v = vitamiini.groups(c), let x = v[1] { out.append("\(x) vitamiini") } }
    for c in out {
      if c.count < 4 { continue }
      if partitiveIa.test(c) { out.append(String(c.dropLast(2))) }
      if partitiveA.test(c) { out.append(String(c.dropLast(1))) }
    }
    for c in out { if let s = vitaminShort.groups(c), let x = s[1] { out.append(x) } }
    return out.filter { $0 != "" }
  }

  static let order: [String: Int] = Dictionary(uniqueKeysWithValues: defs.enumerated().map { ($1.key, $0) })

  public static func findDef(_ name: String) -> MicroDef? {
    for c in candidates(name) { if let def = byName[c] { return def } }
    return nil
  }

  /// English name for a nutrient outside the catalogue.
  public static func englishName(_ name: String) -> String {
    for c in candidates(name) { if let en = fiEn[c] { return en } }
    return name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// mcg/ug/μg → µg; unknown units pass through.
  public static func normUnit(_ u: String) -> String {
    let t = u.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if ["mcg", "ug", "μg", "µg"].contains(t) { return "µg" }
    if t == "mg" { return "mg" }
    if t == "g" { return "g" }
    if t == "iu" || t == "ky" { return "IU" }
    return u.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  static let toMg: [String: Double] = ["g": 1000, "mg": 1, "µg": 0.001]

  /// Between g/mg/µg; vitamin D also from IU. Nil if impossible.
  public static func convert(_ amount: Double, from: String, to: String, key: String? = nil) -> Double? {
    let f = normUnit(from)
    let t = normUnit(to)
    if f == t { return amount }
    if f == "IU" && key == "vitamin_d" && t == "µg" { return amount / 40 }
    if let a = toMg[f], let b = toMg[t] { return amount * a / b }
    return nil
  }

  private static let combining = Pattern("[\\u0300-\\u036f]")
  private static let nonAlnum = Pattern("[^a-z0-9]+")
  private static let edgeUnderscore = Pattern("^_|_$")

  static func slug(_ s: String) -> String {
    let n = norm(s).decomposedStringWithCanonicalMapping
    return edgeUnderscore.replace(nonAlnum.replace(combining.replace(n, ""), "_"), "")
  }

  static func unitSlug(_ u: String) -> String {
    if u == "µg" { return "ug" }
    let s = slug(u)
    return s.isEmpty ? "unit" : s
  }

  /// A Micro from a name, amount and unit (catalogue key/unit when known).
  public static func make(_ name: String, _ amount: Double, _ unit: String) -> Micro? {
    if !(amount >= 0) || !amount.isFinite || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
    if let def = findDef(name) {
      guard let v = convert(amount, from: unit.isEmpty ? def.unit : unit, to: def.unit, key: def.key) else { return nil }
      return Micro(key: def.key, name: def.name, unit: def.unit, amount: v)
    }
    let u = normUnit(unit.isEmpty ? "mg" : unit)
    let en = englishName(name)
    return Micro(key: "x_\(slug(en))_\(unitSlug(u))", name: en, unit: u, amount: amount)
  }

  /// Stored values → canonical English entries (applied when reading).
  public static func canonical(_ list: [Micro]) -> [Micro] {
    let out = list.map { m -> Micro in
      // The source stays with its value (logged data is kept exactly).
      if let def = defs.first(where: { $0.key == m.key }) {
        return Micro(key: m.key, name: def.name, unit: m.unit, amount: m.amount, source: m.source)
      }
      if m.key.hasPrefix("x_"), var made = make(m.name, m.amount, m.unit) {
        made.source = m.source
        return made
      }
      return m
    }
    return merge(saltToSodium(out))
  }

  /// EU labels: salt = sodium × 2.5 (Regulation 1169/2011, Annex I).
  public static let saltPerSodium = 2.5  // science: decisions.md 2026-11-22

  /// 1 g salt = 400 mg sodium; a label with both keeps its sodium.
  public static func saltToSodium(_ list: [Micro]) -> [Micro] {
    guard let salt = list.first(where: { $0.key == "salt" }) else { return list }
    let rest = list.filter { $0.key != "salt" }
    if rest.contains(where: { $0.key == "sodium" }) { return rest }
    return rest + [Micro(key: "sodium", name: "Sodium", unit: "mg", amount: salt.amount * (1000 / saltPerSodium), source: salt.source)]
  }
}
