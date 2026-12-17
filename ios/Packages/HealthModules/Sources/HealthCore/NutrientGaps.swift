// Insights' fiber and micronutrient gaps against the Nordic Nutrition
// Recommendations (Insights.swift has the reference values): coverage from
// meal kcal, supplements and non-meal items in the daily average, salt →
// sodium. Checked by InsightsFixtureTests.
import Foundation

// MARK: - Nutrient gaps

public struct GapItem: Sendable, Equatable {
  public let grams: Double
  public let kcal100g: Double
  public let fiber100g: Double?
  public let micros100: [Micro]
  public let substance: String?

  public init(grams: Double, kcal100g: Double, fiber100g: Double?, micros100: [Micro], substance: String? = nil) {
    self.grams = grams
    self.kcal100g = kcal100g
    self.fiber100g = fiber100g
    self.micros100 = micros100
    self.substance = substance
  }
}

public struct GapExtra: Sendable, Equatable {
  public let items: [GapItem]
  public let intake: [Micro]
  public init(items: [GapItem] = [], intake: [Micro] = []) {
    self.items = items
    self.intake = intake
  }
}

public enum GapStatus: String, Sendable, Codable {
  case below, met, over, unknown
}

public struct NutrientGap: Sendable, Equatable, Identifiable {
  public struct AboveUpper: Sendable, Equatable {
    public let key: String
    public let amount: Double
    public let unit: String
    public let scope: UpperLevel.Scope
    public let avg: Double
  }
  public let key: String
  public let name: String
  public let unit: String
  public let kind: NnrValue.Kind
  public let avg: Double
  public let target: Double
  public let pct: Double
  public let coverage: Double
  public let status: GapStatus
  public let note: String?
  public let aboveUpper: AboveUpper?
  public var id: String { key }
}

public enum NutrientGaps {
  public static let minCoverage = 0.8  // science: decisions.md 2026-11-22
  /// Under this share of the target a shortfall is a clear gap (2026-11-18):
  /// 80–99 % is shown, not counted.
  public static let clearGapBelow = 0.8  // science: decisions.md 2026-11-22
  /// Left out of Micronutrient intake (2026-11-18): fluoride comes mostly
  /// from drinking water and tea, which aren't logged, and labels rarely
  /// list it.
  public static let notCompared: Set<String> = ["fluoride"]

  /// Over a limit, or under 80 % of a target with the labels covering it.
  public static func isClearGap(_ g: NutrientGap) -> Bool {
    g.status == .over || (g.status == .below && g.pct < clearGapBelow * 100)
  }
  public static let kjPerKcal = 4.184
  /// The fewest food-logged days an average is shown for, in any period.
  public static let minDays = 3  // science: decisions.md 2026-12-06
  /// The periods to pick on Micronutrient intake, in days (four since
  /// 2026-11-16; Week, 2 weeks, Month, 6 months and Year before).
  public static let periods: [(days: Int, label: String)] = [
    (7, "7 days"), (30, "30 days"), (182, "6 months"), (365, "Year"),
  ]

  /// A stored period that's no longer offered (2 weeks) reads as 7 days.
  public static func period(_ days: Int) -> Int {
    periods.contains { $0.days == days } ? days : periods[0].days
  }

  /// "week", "2 weeks", … for "the last …".
  public static func periodText(_ days: Int) -> String {
    periods.first { $0.days == days }.map { $0.label.lowercased() } ?? "\(days) days"
  }

  private static func per100(_ item: GapItem, key: String) -> Double? {
    if key == "fiber" { return item.fiber100g }
    if let m = item.micros100.first(where: { $0.key == key }) { return m.amount }
    if key == "sodium", let salt = item.micros100.first(where: { $0.key == "salt" }) {
      return salt.amount * (1000 / Micros.saltPerSodium)
    }
    return nil
  }

  private static func kcalOf(_ i: GapItem) -> Double { (i.kcal100g * i.grams) / 100 }
  private static func amountIn(_ i: GapItem, key: String) -> Double {
    guard let p = per100(i, key: key) else { return 0 }
    return (p * i.grams) / 100
  }
  private static func listAmount(_ list: [Micro], key: String) -> Double {
    list.reduce(0) { $0 + ($1.key == key ? $1.amount : 0) }
  }

  public static func compute(
    days: [[GapItem]], values: [NnrValue], extra: [GapExtra?] = [], upper: [UpperLevel]? = nil
  ) -> (avgKcal: Double, gaps: [NutrientGap], withSupplements: Bool)? {
    let loggedIdx = days.enumerated().compactMap { !$1.isEmpty ? $0 : nil }
    guard !loggedIdx.isEmpty else { return nil }
    let n = Double(loggedIdx.count)
    let meals = loggedIdx.flatMap { days[$0] }
    let extras = loggedIdx.map { i in i < extra.count ? (extra[i] ?? GapExtra()) : GapExtra() }
    let others = extras.flatMap(\.items)
    let intake = extras.flatMap(\.intake)
    let supplementItems = others.filter { $0.substance == "supplement" }

    let mealKcal = meals.reduce(0) { $0 + kcalOf($1) }
    let avgKcal = (mealKcal + others.reduce(0) { $0 + kcalOf($1) }) / n
    let mj = (avgKcal * kjPerKcal) / 1000

    var withSupplements = false
    let raw = values.enumerated().map { idx, v -> (Int, NutrientGap) in
      var amount = 0.0
      var coveredKcal = 0.0
      for i in meals {
        guard per100(i, key: v.key) != nil else { continue }
        amount += amountIn(i, key: v.key)
        coveredKcal += kcalOf(i)
      }
      let fromSupplements =
        supplementItems.reduce(0) { $0 + amountIn($1, key: v.key) } + listAmount(intake, key: v.key)
      if fromSupplements > 0 { withSupplements = true }
      amount += others.reduce(0) { $0 + amountIn($1, key: v.key) } + listAmount(intake, key: v.key)

      let avg = amount / n
      let coverage = mealKcal > 0 ? coveredKcal / mealKcal : 0
      let target = v.perMJ ? v.amount * mj : v.amount
      let pct = target > 0 ? (avg / target) * 100 : 0
      let full = coverage >= minCoverage
      let status: GapStatus =
        if v.kind == .limit {
          avg > target ? .over : full ? .met : .unknown
        } else {
          avg >= target ? .met : full ? .below : .unknown
        }
      let ul = upper?.first { $0.key == v.key && $0.unit == v.unit }
      let ulAvg = ul.map { $0.scope == .supplements ? fromSupplements / n : avg } ?? 0
      let above = ul.flatMap { u in
        ulAvg > u.amount
          ? NutrientGap.AboveUpper(key: u.key, amount: u.amount, unit: u.unit, scope: u.scope, avg: ulAvg) : nil
      }
      return (
        idx,
        NutrientGap(
          key: v.key, name: v.name, unit: v.unit, kind: v.kind, avg: avg, target: target, pct: pct,
          coverage: coverage, status: status, note: v.note, aboveUpper: above)
      )
    }

    // Clear gaps first, then the 80–99 % near misses (2026-11-18).
    func rank(_ g: NutrientGap) -> Int {
      if g.aboveUpper != nil || isClearGap(g) { return 0 }
      return switch g.status {
      case .over, .below: 1
      case .unknown: 2
      case .met: 3
      }
    }
    let sorted = raw.sorted { a, b in
      let ra = rank(a.1)
      let rb = rank(b.1)
      if ra != rb { return ra < rb }
      if a.1.pct != b.1.pct { return a.1.pct < b.1.pct }
      return a.0 < b.0
    }.map(\.1)
    return (avgKcal: avgKcal, gaps: sorted, withSupplements: withSupplements)
  }
}
