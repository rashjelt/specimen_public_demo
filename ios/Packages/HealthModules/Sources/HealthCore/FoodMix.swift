// A mixed food (Food plan step 2c, 2026-11-13): its ingredients in label
// order, each a Fineli food, with grams per 100 g of product. The solver
// proposes the grams from the label's values by least squares (the user's
// decision): never negative, descending in label order, a typed weight kept
// as it is, the sum free to pass 100 g (water lost in cooking). Pure, tested
// in FoodMixTests (and on real table foods in FoodMixDataTests).
import Foundation

/// One ingredient of a mix as saved in `foods.recipe`: the table food and
/// its grams per 100 g of product exactly as confirmed, and whether the
/// number was typed (kept when the rest is solved again). Step 3 (barcode,
/// 2026-11-13): an item names its table under "table", left out for
/// Fineli, so a recipe saved before reads as it was; the code keeps the
/// key "fineli" for the same reason.
public struct RecipeItem: Sendable, Equatable, Hashable, Codable {
  public var table: FoodTable
  public var code: String
  public var grams: Double
  public var typed: Bool

  public init(table: FoodTable = .fineli, code: String, grams: Double, typed: Bool = false) {
    self.table = table
    self.code = code
    self.grams = grams
    self.typed = typed
  }

  enum CodingKeys: String, CodingKey {
    case table, code = "fineli", grams, typed
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    table = try c.decodeIfPresent(FoodTable.self, forKey: .table) ?? .fineli
    code = try c.decode(String.self, forKey: .code)
    grams = try c.decode(Double.self, forKey: .grams)
    typed = try c.decode(Bool.self, forKey: .typed)
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    if table != .fineli { try c.encode(table, forKey: .table) }
    try c.encode(code, forKey: .code)
    try c.encode(grams, forKey: .grams)
    try c.encode(typed, forKey: .typed)
  }
}

public enum FoodMix {
  /// A label's salt (g) from its sodium (mg).
  public static func saltG(sodiumMg mg: Double) -> Double { mg * Micros.saltPerSodium / 1000 }

  /// The label values the solver fits.
  public enum Target: String, Sendable, CaseIterable, Hashable {
    case kcal, fat, saturated, carbs, sugars, fiber, protein, salt

    /// The table column, per 100 g; salt is read from sodium.
    var column: String {
      switch self {
      case .kcal: "Energy kcal"
      case .fat: "Total Fat g"
      case .saturated: "Saturated Fat g"
      case .carbs: "Carbohydrates g"
      case .sugars: "Sugars g"
      case .fiber: "Dietary Fiber g"
      case .protein: "Protein g"
      case .salt: "Sodium mg"
      }
    }

    /// A food's value per 100 g in the label's unit (salt in g).
    public func value(_ food: TableFood) -> Double? {
      guard let v = food.values[column] else { return nil }
      return self == .salt ? FoodMix.saltG(sodiumMg: v) : v
    }

    /// How far off counts as one unit of misfit, so kcal doesn't outweigh
    /// the rest: the EU's label tolerances (European Commission guidance,
    /// 2012) for the nutrients, the app's `FoodTables.labelDiffers` for energy.
    public func scale(_ label: Double) -> Double {
      let x = abs(label)
      let t = FoodMix.tolerance
      switch self {
      case .kcal: return max(FoodTables.labelDiffers.share * x, FoodTables.labelDiffers.kcal)
      case .fat: return x < t.fatLow ? t.fatAbsLow : x <= t.fatHigh ? t.share * x : t.fatAbsHigh
      case .saturated: return x < t.saturatedLow ? t.saturatedAbs : t.share * x
      case .carbs, .sugars, .fiber, .protein: return x < t.macroLow ? t.macroAbsLow : x <= t.macroHigh ? t.share * x : t.macroAbsHigh
      case .salt: return x < t.saltLow ? t.saltAbs : t.share * x
      }
    }
  }

  /// Grams per 100 g of product for each food, in label order. `label`
  /// holds the values the form has; a target is fitted only when every
  /// food has its column. `fixed` (index → grams) are typed and kept.
  /// With nothing to fit, the free weights are 0.
  public static func solve(_ foods: [TableFood], label: [Target: Double], fixed: [Int: Double] = [:]) -> [Double] {
    let n = foods.count
    var w = (0..<n).map { fixed[$0] ?? 0 }
    let free = (0..<n).filter { fixed[$0] == nil }
    guard !free.isEmpty else { return w }
    let targets = Target.allCases.filter { t in label[t] != nil && foods.allSatisfy { t.value($0) != nil } }

    // Rows: (food's value × w / 100 − label) / scale, the fixed part moved right.
    let rows = targets.map { t -> (a: [Double], b: Double) in
      let s = t.scale(label[t]!)
      let a = foods.map { t.value($0)! / 100 / s }
      let fixedPart = fixed.reduce(0.0) { $0 + a[$1.key] * $1.value }
      return (free.map { a[$0] }, label[t]! / s - fixedPart)
    }
    let m = free.count
    // A small ridge makes the minimum unique when there are more
    // ingredients than values: the nearest to zero among the best fits.
    var H = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
    var g = [Double](repeating: 0, count: m)
    for r in rows {
      for i in 0..<m {
        g[i] += r.a[i] * r.b
        for j in 0..<m { H[i][j] += r.a[i] * r.a[j] }
      }
    }
    for i in 0..<m { H[i][i] += 1e-6 }

    let (constraints, start) = order(n: n, free: free, fixed: fixed)
    let x = activeSet(H: H, g: g, constraints: constraints, start: start)
    for (k, i) in free.enumerated() { w[i] = max(0, x[k]) }
    return w
  }

  /// One linear constraint on the free weights: Σ coefficient × x ≥ rhs.
  struct Constraint {
    var c: [Int: Double]
    var rhs: Double
    func value(_ x: [Double]) -> Double { c.reduce(0) { $0 + $1.value * x[$1.key] } }
  }

  /// Descending in label order, never negative: between two free weights
  /// x_i ≥ x_next; next to a typed one a bound (a typed weight before is
  /// the most, one after the least). A typed pair out of order binds
  /// nothing between them but the lower bound. Starts at each free weight's
  /// lowest allowed value, which meets them all.
  static func order(n: Int, free: [Int], fixed: [Int: Double]) -> ([Constraint], [Double]) {
    let at = Dictionary(uniqueKeysWithValues: free.enumerated().map { ($1, $0) })
    var out: [Constraint] = []
    var start = [Double](repeating: 0, count: free.count)
    for (k, i) in free.enumerated() {
      let before = (0..<i).last { fixed[$0] != nil }.flatMap { fixed[$0] }
      let after = (i + 1..<n).first { fixed[$0] != nil }.flatMap { fixed[$0] } ?? 0
      start[k] = after
      if i + 1 < n, let next = at[i + 1] {
        out.append(Constraint(c: [k: 1, next: -1], rhs: 0))
      } else {
        out.append(Constraint(c: [k: 1], rhs: after))
      }
      if i > 0, fixed[i - 1] != nil, let before, before >= after {
        out.append(Constraint(c: [k: -1], rhs: -before))
      }
    }
    return (out, start)
  }

  /// Minimises ½ xᵀHx − gᵀx subject to the constraints (H positive
  /// definite): the primal active-set method (Nocedal and Wright, 16.3),
  /// exact in a few steps for a label's handful of ingredients.
  static func activeSet(H: [[Double]], g: [Double], constraints: [Constraint], start: [Double]) -> [Double] {
    let m = g.count
    var x = start
    var working: [Int] = []
    for _ in 0..<(200 + 20 * (m + constraints.count)) {
      // The step to the best point with the working constraints held.
      let grad = (0..<m).map { i in (0..<m).reduce(0.0) { $0 + H[i][$1] * x[$1] } - g[i] }
      let size = m + working.count
      var K = [[Double]](repeating: [Double](repeating: 0, count: size), count: size)
      var rhs = [Double](repeating: 0, count: size)
      for i in 0..<m {
        for j in 0..<m { K[i][j] = H[i][j] }
        rhs[i] = -grad[i]
      }
      for (r, ci) in working.enumerated() {
        for (j, v) in constraints[ci].c {
          K[m + r][j] = v
          K[j][m + r] = -v
        }
      }
      guard let sol = linearSolve(K, rhs) else { break }
      let p = Array(sol[..<m])
      if p.allSatisfy({ abs($0) < 1e-9 }) {
        let lambda = Array(sol[m...])
        guard let worst = lambda.indices.min(by: { lambda[$0] < lambda[$1] }), lambda[worst] < -1e-12 else { return x }
        working.remove(at: worst)
        continue
      }
      var alpha = 1.0
      var blocking: Int?
      for (ci, con) in constraints.enumerated() where !working.contains(ci) {
        let cp = con.value(p)
        guard cp < -1e-12 else { continue }
        let step = (con.rhs - con.value(x)) / cp
        if step < alpha {
          alpha = max(0, step)
          blocking = ci
        }
      }
      for i in 0..<m { x[i] += alpha * p[i] }
      if let blocking { working.append(blocking) }
    }
    return x
  }

  /// Gaussian elimination with partial pivoting; nil when singular.
  static func linearSolve(_ A: [[Double]], _ b: [Double]) -> [Double]? {
    var a = A
    var y = b
    let n = b.count
    for col in 0..<n {
      guard let p = (col..<n).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }), abs(a[p][col]) > 1e-14 else { return nil }
      a.swapAt(col, p)
      y.swapAt(col, p)
      for r in col + 1..<n where a[r][col] != 0 {
        let f = a[r][col] / a[col][col]
        for c in col..<n { a[r][c] -= f * a[col][c] }
        y[r] -= f * y[col]
      }
    }
    var x = [Double](repeating: 0, count: n)
    for r in stride(from: n - 1, through: 0, by: -1) {
      var s = y[r]
      for c in r + 1..<n { s -= a[r][c] * x[c] }
      x[r] = s / a[r][r]
    }
    return x
  }
}

// MARK: The fill for a mix

/// One ingredient with its weight, its picks (the Fineli food and its
/// crosswalk links) and its profile, for `FoodMix.fill`.
public struct MixPart: Sendable, Equatable {
  public let grams: Double
  public let picks: [FoodTable: TableFood]
  public let profile: FoodProfile?

  public init(grams: Double, picks: [FoodTable: TableFood], profile: FoodProfile? = nil) {
    self.grams = grams
    self.picks = picks
    self.profile = profile
  }
}

extension FoodMix {
  /// A mix's value is given only when the ingredients that have it make up
  /// at least this share of the weight: not analysed is not zero.
  public static let share = 0.9  // science: decisions.md 2026-11-22

  /// The EU's label tolerances (European Commission guidance, 2012), g per
  /// 100 g: under `…Low` the absolute `…Abs`, else ± `share`, capped at
  /// `…AbsHigh` above `…High`; energy is `FoodTables.labelDiffers`.
  public static let tolerance = (share: 0.2, fatLow: 10.0, fatAbsLow: 1.5, fatHigh: 40.0, fatAbsHigh: 8.0, saturatedLow: 4.0, saturatedAbs: 0.8, macroLow: 10.0, macroAbsLow: 2.0, macroHigh: 40.0, macroAbsHigh: 8.0, saltLow: 1.25, saltAbs: 0.375)  // science: decisions.md 2026-11-22

  /// Saved with a mixed value: "mix:fineli,usda"; the parts in table order,
  /// then "estimate".
  public static let prefix = "mix:"
  public static let estimatePart = "estimate"
  static let partOrder = FoodTable.allCases.map(\.rawValue) + [estimatePart]

  /// The parts of a mixed value's source, nil for any other source.
  public static func parts(_ source: String?) -> [String]? {
    guard let source, source.hasPrefix(prefix) else { return nil }
    let parts = source.dropFirst(prefix.count).split(separator: ",").map(String.init)
    return parts.isEmpty ? nil : parts
  }

  /// "Fineli", "Fineli and USDA", "Fineli, Matvaretabellen and USDA".
  public static func label(_ parts: [String]) -> String {
    let words = parts.map { FoodTable(rawValue: $0)?.label ?? $0 }
    guard words.count > 1 else { return words.first ?? "" }
    return words.dropLast().joined(separator: ", ") + " and " + words.last!
  }

  static func part(_ source: String?) -> String? {
    if let t = FoodTables.tableOf(source) { return t.rawValue }
    return source?.hasPrefix(FoodTables.estimatePrefix) == true ? estimatePart : nil
  }

  /// The ingredient's list from a mix: its own values kept as they are,
  /// every filled value worked out again. Each ingredient is filled by the
  /// one set of rules (`FoodTables.fill`, with its links and profile), then
  /// scaled by its grams per 100 g of product and summed. A nutrient is
  /// given when the ingredients that have it (a zero is a value) make up at
  /// least 90 % of the weight; a sum of zero isn't listed.
  public static func fill(_ current: [Micro], parts: [MixPart]) -> [Micro] {
    let own = current.filter { !FoodTables.isFilled($0.source) }
    let taken = Set(own.map(Micros.sameNutrient))
    let total = parts.reduce(0) { $0 + max(0, $1.grams) }
    guard total > 0 else { return Micros.merge(own) }
    var keys: [String] = []
    var sums: [String: (micro: Micro, grams: Double, parts: Set<String>)] = [:]
    for p in parts where p.grams > 0 {
      for m in FoodTables.fill([], picks: p.picks, profile: p.profile, zeros: true) {
        let k = Micros.sameNutrient(m)
        guard !taken.contains(k), let source = part(m.source) else { continue }
        if var s = sums[k] {
          s.micro.amount += (Micros.convert(m.amount, from: m.unit, to: s.micro.unit, key: m.key) ?? 0) * p.grams / 100
          s.grams += p.grams
          s.parts.insert(source)
          sums[k] = s
        } else {
          var first = m
          first.amount = m.amount * p.grams / 100
          sums[k] = (first, p.grams, [source])
          keys.append(k)
        }
      }
    }
    let add = keys.compactMap { k -> Micro? in
      guard var s = sums[k], s.grams >= share * total, s.micro.amount > 0 else { return nil }
      s.micro.source = prefix + partOrder.filter(s.parts.contains).joined(separator: ",")
      return s.micro
    }
    return Micros.merge(own + add)
  }

  /// The mix's kcal and macros per 100 g from each ingredient's own food
  /// (its first table: Fineli, else Matvaretabellen, else USDA), under the
  /// same 90 % rule: for the empty fields, and for the fit line.
  public static func macros(_ parts: [MixPart]) -> [MacroKey: Double] {
    let total = parts.reduce(0) { $0 + max(0, $1.grams) }
    guard total > 0 else { return [:] }
    var out: [MacroKey: Double] = [:]
    for k in [MacroKey.kcal, .fat, .carbs, .fiber, .protein] {
      var sum = 0.0
      var covered = 0.0
      for p in parts where p.grams > 0 {
        guard let v = FoodTable.allCases.lazy.compactMap({ p.picks[$0] }).first?.macro(k) else { continue }
        sum += v * p.grams / 100
        covered += p.grams
      }
      if covered >= share * total { out[k] = sum }
    }
    return out
  }

  /// "Differs from the label: fat 7 g, label 5.5 g" for the mix's sums, by
  /// the one rule (`FoodTables.macroWarning`, `FoodTables.labelDiffers`).
  public static func warning(_ sums: [MacroKey: Double], form: [MacroKey: Double]) -> String? {
    var values: [String: Double] = [:]
    for (k, v) in sums { if let c = FoodTables.macroColumn[k] { values[c] = v } }
    return FoodTables.macroWarning(TableFood(table: .fineli, code: "mix", nameEn: "Mix", values: values), form: form)
  }

  /// The grams shown and saved for a solved weight: to 0.1 g.
  public static func shown(_ grams: Double) -> Double { jsRound(grams * 10) / 10 }
}
