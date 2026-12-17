// Merging and sums (Micros.swift has the catalogue): one line per nutrient,
// combined lines ("A + B"), where a day's nutrient came from, and the
// classes for long lists. Checked by FoodFixtureTests. JavaScript's \w is
// ASCII-only, so the patterns spell it out as [A-Za-z0-9_].
import Foundation

extension Micros {
  // MARK: Merging and sums

  /// Custom ones by name across g/mg/µg.
  public static func sameNutrient(_ m: Micro) -> String {
    m.key.hasPrefix("x_") && toMg[m.unit] != nil ? "x_\(slug(m.name))" : m.key
  }

  /// Sum by nutrient, in catalogue order then custom by name.
  public static func merge(_ list: [Micro]) -> [Micro] {
    var keys: [String] = []
    var byKey: [String: Micro] = [:]
    for m in list {
      let k = sameNutrient(m)
      if var prev = byKey[k] {
        prev.amount += convert(m.amount, from: m.unit, to: prev.unit) ?? 0
        byKey[k] = prev
      } else {
        keys.append(k)
        byKey[k] = m
      }
    }
    return sort(keys.map { byKey[$0]! })
  }

  /// JavaScript's default localeCompare (ICU root collation).
  static func localeCompare(_ a: String, _ b: String) -> ComparisonResult {
    a.compare(b, options: [], range: nil, locale: Locale(identifier: "en_US"))
  }

  public static func sort(_ list: [Micro]) -> [Micro] {
    list.enumerated().sorted { x, y in
      let ia = order[x.element.key] ?? Int.max
      let ib = order[y.element.key] ?? Int.max
      if ia != ib { return ia < ib }
      let c = localeCompare(x.element.name, y.element.name)
      if c != .orderedSame { return c == .orderedAscending }
      return x.offset < y.offset
    }.map(\.element)
  }

  /// Per-100 values → absolute amounts for `amount` g/ml.
  public static func scale(_ per100: [Micro], _ amount: Double) -> [Micro] {
    let f = amount / 100
    return per100.map { Micro(key: $0.key, name: $0.name, unit: $0.unit, amount: $0.amount * f) }
  }

  public static let fatKeys = ["saturated_fat", "mufa", "pufa"]
  public static let fatLabels = ["saturated_fat": "Saturated", "mufa": "Mono", "pufa": "Poly"]
  /// Label lines with their own fields under the main values: the fats,
  /// then sugars (Food plan step 1, 2026-11-13; was sugars first).
  public static let ofWhichKeys = fatKeys + ["sugars"]
  public static let ofWhichLabels = ["sugars": "Sugars", "saturated_fat": "Saturated", "mufa": "Mono", "pufa": "Poly"]
  public static func isOfWhich(_ key: String) -> Bool { ofWhichKeys.contains(key) }

  static let notMicros: Set<String> = Set(fatKeys + ["trans_fat", "sugars", "starch", "salt", "cholesterol", "caffeine", "nicotine"])
  public static let coveredMin = 4  // science: decisions.md 2026-11-22

  /// At least 4 real micronutrients.
  public static func hasMicronutrients(_ micros: [Micro]) -> Bool {
    micros.filter { !notMicros.contains($0.key) }.count >= coveredMin
  }

  public static func amount(_ micros: [Micro], _ key: String) -> Double? { micros.first { $0.key == key }?.amount }

  /// Has its micronutrients, or is a supplement.
  public static func covered(_ micros: [Micro], substance: String?) -> Bool {
    substance == "supplement" || hasMicronutrients(micros)
  }

  /// "Saturated 8.2, Mono 14, Poly 5.1 g", nil when none recorded.
  public static func fatBreakdown(_ micros: [Micro]) -> String? {
    let parts = fatKeys.compactMap { k in amount(micros, k).map { "\(fatLabels[k]!) \(Format.amount($0))" } }
    return parts.isEmpty ? nil : "\(parts.joined(separator: ", ")) g"
  }

  static func combinedParts(_ m: Micro) -> [String]? {
    if !m.key.hasPrefix("x_") { return nil }
    let parts = m.name.split(separator: "+", omittingEmptySubsequences: false)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    return parts.count >= 2 ? parts : nil
  }

  /// A combined line ("A + B") filled per list from its parts.
  public static func fillCombined(_ lists: [[Micro]]) -> [[Micro]] {
    var keys: [String] = []
    var combined: [String: (line: Micro, parts: [String])] = [:]
    for list in lists {
      // Only a combined line needs its key (a regex on custom names).
      for m in list {
        guard let parts = combinedParts(m) else { continue }
        let k = sameNutrient(m)
        guard combined[k] == nil else { continue }
        keys.append(k)
        combined[k] = (m, parts.compactMap { make($0, 0, "") }.map(sameNutrient))
      }
    }
    if combined.isEmpty { return lists }
    return lists.map { list in
      let have = Set(list.map(sameNutrient))
      var add: [Micro] = []
      for k in keys where !have.contains(k) {
        let (line, parts) = combined[k]!
        var sum = 0.0
        var found = false
        for m in list where parts.contains(sameNutrient(m)) {
          guard let v = convert(m.amount, from: m.unit, to: line.unit) else { continue }
          sum += v
          found = true
        }
        if found { add.append(Micro(key: line.key, name: line.name, unit: line.unit, amount: sum)) }
      }
      return add.isEmpty ? list : list + add
    }
  }

  private static let innerSpaces = Pattern("\\s+")

  /// A day's totals with each food and supplement that gave them, largest first.
  /// One pass (step 1 of the Food plan, 2026-11-13): each value is keyed
  /// once and filed under its nutrient, where it used to rescan every list
  /// for every total (`sameNutrient` runs a regex on custom names). The
  /// sums run in the same order as `merge`, so the numbers are the same.
  public static func sources(_ foods: [(name: String, micros: [Micro])], others: [(name: String, micros: [Micro])] = [])
    -> [MicroWithSources]
  {
    let filled = fillCombined(foods.map(\.micros))
    let lists = foods.enumerated().map { (name: $1.name, micros: filled[$0]) } + others
    let fi = Locale(identifier: "fi_FI")
    // Per nutrient, in first-seen order: each value with its list's index.
    var keys: [String] = []
    var byKey: [String: [(list: Int, micro: Micro)]] = [:]
    for (i, l) in lists.enumerated() {
      for m in l.micros {
        let k = sameNutrient(m)
        if byKey[k] == nil { keys.append(k) }
        byKey[k, default: []].append((i, m))
      }
    }
    // A list's name and its case-blind id, worked out once per list.
    var names: [(name: String, id: String)?] = Array(repeating: nil, count: lists.count)
    func named(_ i: Int) -> (name: String, id: String) {
      if let n = names[i] { return n }
      let name = innerSpaces.replace(lists[i].name.trimmingCharacters(in: .whitespacesAndNewlines), " ")
      let n = (name: name, id: name.lowercased(with: fi))
      names[i] = n
      return n
    }
    // merge(): the first value's unit, the rest added in list order.
    let totals = sort(
      keys.map { k in
        let values = byKey[k]!
        var total = values[0].micro
        total.source = nil  // a day's total has many sources, listed below it
        for v in values.dropFirst() { total.amount += convert(v.micro.amount, from: v.micro.unit, to: total.unit) ?? 0 }
        return total
      })
    return totals.map { total in
      var order: [String] = []
      var byName: [String: (name: String, amount: Double)] = [:]
      for (i, m) in byKey[sameNutrient(total)]! {
        let v = convert(m.amount, from: m.unit, to: total.unit) ?? 0
        if !(v > 0) { continue }
        let (name, id) = named(i)
        if let prev = byName[id] {
          byName[id] = (prev.name, prev.amount + v)
        } else {
          order.append(id)
          byName[id] = (name, v)
        }
      }
      let list = order.map { byName[$0]! }.enumerated().sorted { a, b in
        if a.element.amount != b.element.amount { return a.element.amount > b.element.amount }
        let c = localeCompare(a.element.name, b.element.name)
        if c != .orderedSame { return c == .orderedAscending }
        return a.offset < b.offset
      }.map {
        MicroWithSources.Source(
          name: $0.element.name, amount: $0.element.amount,
          share: total.amount > 0 ? $0.element.amount / total.amount : 0)
      }
      return MicroWithSources(micro: total, sources: list)
    }
  }

  // MARK: Classes

  static let groupOfKey: [String: MicroGroup] = {
    var m: [String: MicroGroup] = [
      "saturated_fat": .fats, "mufa": .fats, "pufa": .fats, "trans_fat": .fats, "omega3": .fats, "cholesterol": .fats,
      "salt": .minerals, "sodium": .minerals,
    ]
    for k in [
      "vitamin_a", "vitamin_d", "vitamin_e", "vitamin_k", "vitamin_c", "thiamin", "riboflavin", "niacin",
      "pantothenic_acid", "vitamin_b6", "biotin", "folate", "vitamin_b12",
    ] { m[k] = .vitamins }
    for k in [
      "potassium", "chloride", "calcium", "phosphorus", "magnesium", "iron", "zinc", "copper", "manganese", "fluoride",
      "selenium", "chromium", "molybdenum", "iodine",
    ] { m[k] = .minerals }
    return m
  }()

  static let amino: Set<String> = [
    "alanine", "arginine", "asparagine", "aspartic acid", "aspartate", "cysteine", "cystine", "glutamic acid",
    "glutamate", "glutamine", "glycine", "histidine", "isoleucine", "leucine", "lysine", "methionine", "phenylalanine",
    "proline", "serine", "threonine", "tryptophan", "tyrosine", "valine", "taurine", "citrulline", "ornithine",
    "beta-alanine", "hydroxyproline", "bcaa", "eaa", "branched-chain amino acids", "essential amino acids",
  ]
  // JavaScript's \b and \w are ASCII: spelled out with lookarounds.
  private static let w = "[A-Za-z0-9_]"
  private static let fatName = Pattern(
    "(?<!\(w))(fats?|fatty|omega|linole\(w)*|oleic|epa|dha|dpa|\(w)*sterols?|\(w)*stanols?)(?!\(w))")
  static let mineralName: Set<String> = ["boron", "silicon", "nickel", "vanadium", "sulfur", "sulphur", "cobalt", "lithium"]
  private static let lPrefix = Pattern("^l[- ]")
  private static let vitaminWord = Pattern("^vitamin(?!\(w))")
  private static let plus = Pattern("\\s*\\+\\s*")

  static func nameGroup(_ name: String) -> MicroGroup {
    let n = lPrefix.replace(name.lowercased(), "").trimmingCharacters(in: .whitespacesAndNewlines)
    if vitaminWord.test(n) { return .vitamins }
    if mineralName.contains(n) { return .minerals }
    let sep = "\u{1}"
    let parts = plus.replace(n, sep).components(separatedBy: sep).map { lPrefix.replace($0, "") }
    if parts.allSatisfy({ amino.contains($0) }) { return .amino }
    if fatName.test(n) { return .fats }
    return .other
  }

  public static func group(key: String, name: String) -> MicroGroup {
    if key == "caffeine" || key == "nicotine" { return .other }
    return groupOfKey[key] ?? nameGroup(name)
  }

  /// The list split into its classes, empty ones left out, order inside kept.
  /// Each item's class worked out once (a name regex for custom ones), not
  /// once per class.
  public static func grouped<T>(_ list: [T], key: (T) -> String, name: (T) -> String) -> [(group: MicroGroup, items: [T])] {
    var byGroup: [MicroGroup: [T]] = [:]
    for item in list { byGroup[group(key: key(item), name: name(item)), default: []].append(item) }
    return MicroGroup.allCases.compactMap { g in byGroup[g].map { (g, $0) } }
  }

  /// Absolute amounts in intake entries (supplements and calorie-free
  /// caffeine), dose × content per unit; caffeine and nicotine themselves
  /// aren't nutrients.
  public static func intakeMicros(_ entries: [(substance: String, dose: Double, content: [Micro])]) -> [Micro] {
    merge(
      entries.filter { $0.substance == "supplement" || $0.substance == "caffeine" }.flatMap { e in
        e.content.filter { $0.key != "caffeine" && $0.key != "nicotine" }.map {
          Micro(key: $0.key, name: $0.name, unit: $0.unit, amount: $0.amount * e.dose)
        }
      })
  }
}
