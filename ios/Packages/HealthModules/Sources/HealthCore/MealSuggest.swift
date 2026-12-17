// Food → Suggest a meal (step 4b): fill what's left of today's calories and protein with a saved
// meal changed as little as possible (0.5–2× each amount), a meal + one
// protein-dense ingredient, or a single ingredient; solved exactly as a
// linear program (LinearProgram.swift). Checked in
// GoalFixtureTests.
import Foundation

public struct SuggestFood: Sendable, Equatable {
  public var id: String
  public var name: String
  public var unit: String
  public var per100: Per100
  public var portion: Double
  public init(id: String, name: String, unit: String, per100: Per100, portion: Double) {
    self.id = id
    self.name = name
    self.unit = unit
    self.per100 = per100
    self.portion = portion
  }
}

public struct SuggestMeal: Sendable, Equatable {
  public var id: String
  public var name: String
  public var items: [(foodId: String, grams: Double)]
  public init(id: String, name: String, items: [(foodId: String, grams: Double)]) {
    self.id = id
    self.name = name
    self.items = items
  }
  public static func == (a: SuggestMeal, b: SuggestMeal) -> Bool {
    a.id == b.id && a.name == b.name && a.items.map(\.foodId) == b.items.map(\.foodId) && a.items.map(\.grams) == b.items.map(\.grams)
  }
}

public struct SuggestInput: Sendable {
  public var kcalLeft: Double
  public var proteinLeft: Double
  public var meals: [SuggestMeal]
  /// In first-seen order (as the fixtures expect).
  public var foods: [SuggestFood]
  public var uses: [String: Double]
  public var usualTime: [String: Double]
  public var nowMin: Double
  public var declined: Set<String>
  public init(
    kcalLeft: Double, proteinLeft: Double, meals: [SuggestMeal], foods: [SuggestFood], uses: [String: Double],
    usualTime: [String: Double], nowMin: Double, declined: Set<String>
  ) {
    self.kcalLeft = kcalLeft
    self.proteinLeft = proteinLeft
    self.meals = meals
    self.foods = foods
    self.uses = uses
    self.usualTime = usualTime
    self.nowMin = nowMin
    self.declined = declined
  }
}

public struct SuggestedItem: Sendable, Equatable {
  public var foodId: String
  public var name: String
  public var unit: String
  public var grams: Double
  public var usual: Double?
  public var per100: Per100
}

public struct Suggestion: Sendable, Equatable, Identifiable {
  public var key: String
  public var name: String
  public var mealId: String?
  public var items: [SuggestedItem]
  public var kcal, protein, carbs, fat: Double
  public var meets: Bool
  public var note: String?
  public var change: Double
  public var addOn: String?
  public var score: Double
  public var id: String { key + "|" + name }
}

// MARK: - Suggest a meal

public enum MealSuggest {
  public static let kcalTolerance = 20.0
  public static let proteinOver = 20.0
  public static let minScale = 0.5
  public static let maxScale = 2.0
  public static let proteinDense = 0.5
  static let kcalFit = 40.0
  static let proteinFit = 1.0
  static let missWeight = 1000.0
  static let addOnCost = 1.0
  static let maxAddOns = 5
  static let maxSingleFoods = 15

  struct Part {
    var food: SuggestFood
    var base: Double
    var added: Bool
  }

  static func kcalOf(_ f: SuggestFood, _ g: Double) -> Double { f.per100.kcal * g / 100 }
  static func proteinOf(_ f: SuggestFood, _ g: Double) -> Double { f.per100.protein * g / 100 }
  static func step(_ g: Double) -> Double { g < 20 ? 1 : 5 }

  static func optimize(_ parts: [Part], _ K: Double, _ P: Double) -> [Double]? {
    let n = parts.count
    let nv = 2 * n + 3
    let SK = 2 * n
    let SP = 2 * n + 1
    let EP = 2 * n + 2
    let k = parts.map { kcalOf($0.food, $0.base) }
    let pr = parts.map { proteinOf($0.food, $0.base) }
    let baseK = k.reduce(0, +)
    let baseP = pr.reduce(0, +)
    func nutrient(_ v: [Double]) -> [Double] {
      var a = [Double](repeating: 0, count: nv)
      for (i, x) in v.enumerated() {
        a[2 * i] = x
        a[2 * i + 1] = -x
      }
      return a
    }
    var c = [Double](repeating: 1, count: nv)
    c[SK] = missWeight / max(K, 1)
    c[SP] = missWeight / max(P, 1)
    c[EP] = c[SP]
    var rows: [LinearProgram.Row] = []
    for i in 0..<n {
      var up = [Double](repeating: 0, count: nv)
      up[2 * i] = 1
      rows.append(.init(a: up, sense: .le, b: maxScale - 1))
      var down = [Double](repeating: 0, count: nv)
      down[2 * i + 1] = 1
      rows.append(.init(a: down, sense: .le, b: 1 - minScale))
    }
    rows.append(.init(a: nutrient(k), sense: .le, b: K - baseK))
    var kRow = nutrient(k)
    kRow[SK] = 1
    rows.append(.init(a: kRow, sense: .ge, b: K - kcalTolerance - baseK))
    if P > 0 {
      var lo = nutrient(pr)
      lo[SP] = 1
      rows.append(.init(a: lo, sense: .ge, b: P - baseP))
      var hi = nutrient(pr)
      hi[EP] = -1
      rows.append(.init(a: hi, sense: .le, b: P + proteinOver - baseP))
    }
    guard case .optimal(let x, _) = LinearProgram.solve(c, rows) else { return nil }
    return (0..<n).map { 1 + x[2 * $0] - x[2 * $0 + 1] }
  }

  static func roundAmounts(_ parts: [Part], _ scales: [Double], _ K: Double) -> [Double] {
    let lo = parts.map { $0.base * minScale }
    let hi = parts.map { $0.base * maxScale }
    var g = parts.enumerated().map { i, p -> Double in
      let s = step(p.base * scales[i])
      let r = jsRound(p.base * scales[i] / s) * s
      return min(max(r, (lo[i] / s).rounded(.up) * s), (hi[i] / s).rounded(.down) * s)
    }
    func total() -> Double { parts.enumerated().reduce(0) { $0 + kcalOf($1.element.food, g[$1.offset]) } }
    var guardN = 0
    while guardN < 200 && total() > K {
      var pick = -1
      for i in parts.indices {
        if g[i] - step(g[i]) < lo[i] - 1e-9 || parts[i].food.per100.kcal <= 0 { continue }
        let density = parts[i].food.per100.protein / parts[i].food.per100.kcal
        if pick < 0 || density < parts[pick].food.per100.protein / parts[pick].food.per100.kcal { pick = i }
      }
      if pick < 0 { break }
      g[pick] -= step(g[pick])
      guardN += 1
    }
    return g
  }

  static func evaluate(_ parts: [Part], _ grams: [Double], _ K: Double, _ P: Double)
    -> (kcal: Double, protein: Double, carbs: Double, fat: Double, meets: Bool, note: String?, change: Double, miss: Double)
  {
    var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0
    for (i, p) in parts.enumerated() {
      let f = grams[i] / 100
      kcal += p.food.per100.kcal * f
      protein += p.food.per100.protein * f
      carbs += p.food.per100.carbs * f
      fat += p.food.per100.fat * f
    }
    let under = max(0, K - kcal)
    let short = P > 0 ? max(0, P - protein) : 0
    let over = P > 0 ? max(0, protein - (P + proteinOver)) : 0
    var notes: [String] = []
    if under > kcalFit { notes.append("Calories \(Int(jsRound(under))) under") }
    if short > proteinFit { notes.append("Protein \(Int(jsRound(short))) g short") }
    if over > proteinFit { notes.append("Protein \(Int(jsRound(over))) g over the +\(Int(proteinOver)) g") }
    let change = parts.enumerated().reduce(0) { $0 + abs(grams[$1.offset] / $1.element.base - 1) }
    return (
      kcal, protein, carbs, fat, notes.isEmpty, notes.isEmpty ? nil : notes.joined(separator: ", "), change,
      under / max(K, 1) + (short + over) / max(P, 1)
    )
  }

  static func build(_ key: String, _ name: String, _ mealId: String?, _ parts: [Part], _ input: SuggestInput, _ addOn: String?)
    -> Suggestion?
  {
    let K = input.kcalLeft
    let P = input.proteinLeft
    guard let scales = optimize(parts, K, P) else { return nil }
    let grams = roundAmounts(parts, scales, K)
    let e = evaluate(parts, grams, K, P)
    if e.kcal > K + 0.5 { return nil }
    let change = e.change + (addOn != nil ? addOnCost : 0)
    let familiar = min(input.uses[key] ?? 0, 10) / 10
    let atThisTime = input.usualTime[key].map { abs($0 - input.nowMin) <= 90 ? 1.0 : 0 } ?? 0
    let declined = input.declined.contains(key) ? 1.0 : 0
    let score = (e.meets ? 0 : 1000 + 100 * e.miss) + change - 0.5 * familiar - 0.3 * atThisTime + declined
    return Suggestion(
      key: key, name: name, mealId: mealId,
      items: parts.enumerated().map { i, p in
        SuggestedItem(
          foodId: p.food.id, name: p.food.name, unit: p.food.unit, grams: grams[i], usual: p.added ? nil : p.base,
          per100: p.food.per100)
      }, kcal: e.kcal, protein: e.protein, carbs: e.carbs, fat: e.fat, meets: e.meets, note: e.note, change: change,
      addOn: addOn, score: score)
  }

  static func proteinShare(_ f: SuggestFood) -> Double { f.per100.kcal > 0 ? Nutrition.energyFactors.protein * f.per100.protein / f.per100.kcal : 0 }

  /// Ranked suggestions, best first.
  public static func suggest(_ input: SuggestInput) -> [Suggestion] {
    if input.kcalLeft <= 0 { return [] }
    func byUse(_ a: SuggestFood, _ b: SuggestFood) -> Double {
      let d = (input.uses["food:\(b.id)"] ?? 0) - (input.uses["food:\(a.id)"] ?? 0)
      if d != 0 { return d }
      return Double(compareNames(a.name, b.name))
    }
    let byId = Dictionary(input.foods.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
    let foods = input.foods.filter { $0.per100.kcal > 0 }
    let addOns = Array(
      foods.filter { proteinShare($0) >= proteinDense }
        .sorted { a, b in
          let u = byUse(a, b)
          return u != 0 ? u < 0 : proteinShare(b) - proteinShare(a) < 0
        }
        .prefix(maxAddOns))
    var out: [Suggestion] = []
    for m in input.meals {
      var parts: [Part] = []
      for it in m.items {
        guard let food = byId[it.foodId], it.grams > 0 else {
          parts = []
          break
        }
        parts.append(Part(food: food, base: it.grams, added: false))
      }
      if parts.isEmpty { continue }
      let key = "meal:\(m.id)"
      var best = build(key, m.name, m.id, parts, input, nil)
      if let b = best, input.proteinLeft > 0, b.protein < input.proteinLeft - proteinFit {
        for f in addOns {
          if parts.contains(where: { $0.food.id == f.id }) { continue }
          if let s = build(key, "\(m.name) + \(f.name)", m.id, parts + [Part(food: f, base: f.portion, added: true)], input, f.name),
            best == nil || s.score < best!.score
          {
            best = s
          }
        }
      }
      if let best { out.append(best) }
    }
    for f in foods.sorted(by: { byUse($0, $1) < 0 }).prefix(maxSingleFoods) {
      if let s = build("food:\(f.id)", f.name, nil, [Part(food: f, base: f.portion, added: false)], input, nil) { out.append(s) }
    }
    return out.sorted { a, b in a.score != b.score ? a.score < b.score : compareNames(a.name, b.name) < 0 }
  }

  /// JavaScript's localeCompare for names (case-insensitive first, as ICU's root collation).
  public static func compareNames(_ a: String, _ b: String) -> Int {
    switch a.compare(b, options: [], range: nil, locale: Locale(identifier: "en")) {
    case .orderedAscending: -1
    case .orderedDescending: 1
    case .orderedSame: 0
    }
  }
}
