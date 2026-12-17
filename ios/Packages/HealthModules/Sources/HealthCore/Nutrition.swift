// Nutrition math (label values per
// 100 g → item → meal → day → week/month, the eating window, fasting days)
// (the meal-time and month helpers are in FoodDay.swift). Checked by
// FoodFixtureTests.
import Foundation

/// Food-label values per 100 g (or 100 ml). Fiber is optional on labels.
public struct Per100: Sendable, Equatable, Codable {
  public var kcal: Double
  public var protein: Double
  public var carbs: Double
  public var fat: Double
  public var fiber: Double?

  public init(kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double?) {
    self.kcal = kcal
    self.protein = protein
    self.carbs = carbs
    self.fat = fat
    self.fiber = fiber
  }
}

/// Absolute amounts. `fiber` is nil when no item had a fiber value.
public struct Macros: Sendable, Equatable, Codable {
  public var kcal: Double
  public var protein: Double
  public var carbs: Double
  public var fat: Double
  public var fiber: Double?

  public init(kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double?) {
    self.kcal = kcal
    self.protein = protein
    self.carbs = carbs
    self.fat = fat
    self.fiber = fiber
  }

  public static let zero = Macros(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: nil)
}

/// A logged item's tags: its ABV snapshot and the food's substance snapshot.
public struct MealTagItem: Sendable, Equatable {
  public let abv: Double?
  public let substance: String?
  public init(abv: Double?, substance: String?) {
    self.abv = abv
    self.substance = substance
  }
}

/// The minimal shape of a logged entry for the day/week math.
public struct EntryLike: Sendable, Equatable {
  public struct Item: Sendable, Equatable {
    public let grams: Double
    public let per100: Per100
    public init(grams: Double, per100: Per100) {
      self.grams = grams
      self.per100 = per100
    }
  }
  public let day: String
  public let eatenAt: String?
  public let items: [Item]
  /// Only drinks, caffeine foods or supplement foods: counts in calories, not as a meal.
  public let notMeal: Bool
  public let alcoholG: Double

  public init(day: String, eatenAt: String?, items: [Item], notMeal: Bool = false, alcoholG: Double = 0) {
    self.day = day
    self.eatenAt = eatenAt
    self.items = items
    self.notMeal = notMeal
    self.alcoholG = alcoholG
  }
}

/// First and last meal time on a food day, in minutes since local midnight.
public struct EatingWindow: Sendable, Equatable {
  public let firstMin: Double
  public let lastMin: Double
  /// last − first; 0 with a single timed meal.
  public let windowMin: Double
}

public struct DaySummary: Sendable, Equatable {
  public let day: String
  /// Everything logged, drinks included.
  public let totals: Macros
  public let entryCount: Int
  /// From meals only (drinks, energy drinks and supplements aren't meals).
  public let window: EatingWindow?
  /// At least one meal, or a fasting day: an unlogged day is unknown, not zero.
  public let logged: Bool
  public let hasMeal: Bool
  public let fasted: Bool
  public let alcoholG: Double
}

/// Your answer for a food day with 0–50 kcal.
public enum FoodDayMark: String, Sendable, Codable, Equatable {
  case fasted
  case notLogged = "not_logged"
}

public struct FoodDayMarkRow: Sendable, Equatable {
  public let day: String
  public let status: FoodDayMark
  public init(day: String, status: FoodDayMark) {
    self.day = day
    self.status = status
  }
}

/// Totals and averages over a span of food days.
public struct RangeSummary: Sendable, Equatable {
  public struct Day: Sendable, Equatable {
    public let day: String
    /// nil when nothing was logged.
    public let totals: Macros?
    public let target: Double?
  }
  public let from: String
  public let to: String
  public let days: [Day]
  public let daysLogged: Int
  public let totalKcal: Double
  /// Averages over logged days.
  public let avgKcal: Double?
  public let avgProtein: Double?
  public let avgCarbs: Double?
  public let avgFat: Double?
  public let avgFiber: Double?
  /// Sum of each day's own goal (nil without goals).
  public let rangeTarget: Double?
  public let avgFirstMin: Double?
  public let avgLastMin: Double?
  public let avgWindowMin: Double?
}

public struct WeekSummary: Sendable, Equatable {
  public let range: RangeSummary
  public let weekStart: String
  public let week: Int
  public var weeklyTarget: Double? { range.rangeTarget }
  /// weeklyTarget − totalKcal.
  public var remainingKcal: Double? { range.rangeTarget.map { $0 - range.totalKcal } }
}

public enum Nutrition {
  /// A food day with at most this many kcal and no meal can be a fasting day.
  public static let fastingMaxKcal = 50.0  // science: decisions.md 2026-11-22
  /// g of protein per kg body weight for a meal to count as ✓P.
  public static let proteinPerMealGPerKg = 0.4  // science: decisions.md 2026-11-21
  /// Meals a day with that much protein to aim for (Protein per meal's text
  /// "3–4"; its chart's line at the low end).
  public static let proteinMealsPerDay = (low: 3, high: 4)  // science: decisions.md 2026-12-07
  /// g of protein per kg a day: Morton 2018's breakpoint and its range's top.
  public static let proteinDayGPerKg = (low: 1.6, high: 2.2)  // science: decisions.md 2026-12-07
  /// kcal per g of alcohol (EU energy factor).
  public static let alcoholKcalPerG = 7.0  // science: decisions.md 2026-11-22
  /// kcal per g (EU energy factors, Regulation 1169/2011, Annex XIV).
  public static let energyFactors = (fat: 9.0, carbs: 4.0, polyols: 2.4, protein: 4.0, fibre: 2.0)  // science: decisions.md 2026-11-22

  public static func itemMacros(_ p: Per100, grams: Double) -> Macros {
    let f = grams / 100
    return Macros(
      kcal: p.kcal * f, protein: p.protein * f, carbs: p.carbs * f, fat: p.fat * f, fiber: p.fiber.map { $0 * f })
  }

  public static func sumMacros(_ list: [Macros]) -> Macros {
    list.reduce(Macros.zero) { a, m in
      Macros(
        kcal: a.kcal + m.kcal, protein: a.protein + m.protein, carbs: a.carbs + m.carbs, fat: a.fat + m.fat,
        fiber: m.fiber == nil ? a.fiber : (a.fiber ?? 0) + m.fiber!)
    }
  }

  public static func entryMacros(_ items: [EntryLike.Item]) -> Macros {
    sumMacros(items.map { itemMacros($0.per100, grams: $0.grams) })
  }

  /// Not a meal: an entry made only of drinks, caffeine foods or supplement foods.
  public static func isNonMealEntry(_ items: [MealTagItem]) -> Bool {
    !items.isEmpty && items.allSatisfy { $0.abv != nil || $0.substance != nil }
  }

  /// "drink", "caffeine" or "supplement" for a non-meal entry; nil for a meal.
  public static func nonMealKind(_ items: [MealTagItem]) -> String? {
    if !isNonMealEntry(items) { return nil }
    if items.allSatisfy({ $0.substance == "supplement" }) { return "supplement" }
    return items.contains { $0.abv != nil } ? "drink" : "caffeine"
  }

  /// From the food day's eaten_at times; nil if none are known.
  public static func eatingWindow(_ eatenAts: [String?], day: String) -> EatingWindow? {
    let mins = eatenAts.compactMap { $0 }.compactMap { FoodDay.foodDayMinutes($0, day: day) }
    guard let first = mins.min(), let last = mins.max() else { return nil }
    return EatingWindow(firstMin: first, lastMin: last, windowMin: last - first)
  }

  /// The food day's last timed meal (latest on that day), or nil.
  public static func lastMealAt(_ eatenAts: [String?], day: String) -> String? {
    lastMealAt(eatenAts) { FoodDay.foodDayMinutes($0, day: day) ?? 0 }
  }

  /// The meal latest by `minutes` (the later of equal times), or nil: the
  /// export passes its own time zone's minutes.
  static func lastMealAt(_ eatenAts: [String?], minutes: (String) -> Double) -> String? {
    var best: (at: String, min: Double)?
    for t in eatenAts {
      guard let t else { continue }
      let m = minutes(t)
      if best.map({ m >= $0.min }) ?? true { best = (t, m) }
    }
    return best?.at
  }

  /// Latest eaten first; entries without a time last, latest logged first.
  public static func byTimeEaten<T>(_ entries: [T], eatenAt: (T) -> String?, createdAt: (T) -> String) -> [T] {
    let keyed = entries.enumerated().map { i, e in
      (i, e, eatenAt(e).flatMap(parseMs) ?? -Double.infinity, parseMs(createdAt(e)) ?? 0)
    }
    return keyed.sorted { a, b in
      if a.2 != b.2 { return a.2 > b.2 }
      if a.3 != b.3 { return a.3 > b.3 }
      return a.0 < b.0
    }.map(\.1)
  }

  public static func loggedDay(_ days: [String: DaySummary], _ day: String) -> DaySummary? {
    guard let s = days[day], s.logged else { return nil }
    return s
  }

  public static func fastedDays(_ marks: [FoodDayMarkRow]) -> Set<String> {
    Set(marks.filter { $0.status == .fasted }.map(\.day))
  }

  /// No meal and at most 50 kcal (nothing logged counts).
  public static func canBeFasting(_ s: DaySummary?) -> Bool {
    guard let s else { return true }
    return !s.hasMeal && s.totals.kcal <= fastingMaxKcal
  }

  /// Today's question the morning after: the day's kcal, or nil when there's
  /// nothing to ask (answered, or marked not logged for food: `DayMarks`).
  public static func fastingQuestion(
    _ days: [String: DaySummary], _ marks: [FoodDayMarkRow], _ day: String, foodMarked: Set<String> = []
  ) -> Double? {
    if foodMarked.contains(day) || marks.contains(where: { $0.day == day }) { return nil }
    let s = days[day]
    return canBeFasting(s) ? (s?.totals.kcal ?? 0) : nil
  }

  /// Entries by food day. Days without entries are absent, except fasted ones.
  public static func summarizeDays(_ entries: [EntryLike], fasted: Set<String> = []) -> [String: DaySummary] {
    var byDay: [String: [EntryLike]] = [:]
    for e in entries { byDay[e.day, default: []].append(e) }
    var out: [String: DaySummary] = [:]
    for (day, list) in byDay {
      let meals = list.filter { !$0.notMeal }
      out[day] = DaySummary(
        day: day, totals: sumMacros(list.map { entryMacros($0.items) }), entryCount: list.count,
        window: eatingWindow(meals.map(\.eatenAt), day: day), logged: !meals.isEmpty || fasted.contains(day),
        hasMeal: !meals.isEmpty, fasted: fasted.contains(day), alcoholG: list.reduce(0) { $0 + $1.alcoholG })
    }
    for day in fasted where out[day] == nil {
      out[day] = DaySummary(
        day: day, totals: .zero, entryCount: 0, window: nil, logged: true, hasMeal: false, fasted: true, alcoholG: 0)
    }
    return out
  }

  public static func summarizeRange(
    _ days: [String: DaySummary], from: String, to: String, goal: (String) -> Double?
  ) -> RangeSummary {
    let n = WeightTrend.daysBetween(from, to) + 1
    let span = (0..<max(0, n)).map { i -> (day: String, s: DaySummary?, target: Double?) in
      let day = FoodDay.addDays(from, i)
      return (day, loggedDay(days, day), goal(day))
    }
    let logged = span.compactMap(\.s)
    let windows = logged.compactMap(\.window)
    let targets = span.map(\.target)
    return RangeSummary(
      from: from, to: to,
      days: span.map { .init(day: $0.day, totals: $0.s?.totals, target: $0.target) },
      daysLogged: logged.count,
      totalKcal: Stats.sum(logged.map(\.totals.kcal)),
      avgKcal: Stats.mean(logged.map(\.totals.kcal)),
      avgProtein: Stats.mean(logged.map(\.totals.protein)),
      avgCarbs: Stats.mean(logged.map(\.totals.carbs)),
      avgFat: Stats.mean(logged.map(\.totals.fat)),
      avgFiber: Stats.mean(logged.compactMap(\.totals.fiber)),
      rangeTarget: targets.allSatisfy { $0 != nil } ? Stats.sum(targets.map { $0! }) : nil,
      avgFirstMin: Stats.mean(windows.map(\.firstMin)),
      avgLastMin: Stats.mean(windows.map(\.lastMin)),
      avgWindowMin: Stats.mean(windows.map(\.windowMin)))
  }

  public static func summarizeWeek(_ days: [String: DaySummary], _ anyDay: String, goal: (String) -> Double?)
    -> WeekSummary
  {
    let start = FoodDay.weekStart(anyDay)
    let r = summarizeRange(days, from: start, to: FoodDay.addDays(start, 6), goal: goal)
    return WeekSummary(range: r, weekStart: start, week: FoodDay.isoWeek(start))
  }

  public static func summarizeMonth(_ days: [String: DaySummary], _ anyDay: String, goal: (String) -> Double?)
    -> RangeSummary
  {
    summarizeRange(days, from: FoodDay.monthStart(anyDay), to: FoodDay.monthEnd(anyDay), goal: goal)
  }

  public static func proteinPerKg(_ proteinG: Double, _ bodyKg: Double?) -> Double? {
    guard let bodyKg, bodyKg > 0 else { return nil }
    return proteinG / bodyKg
  }

  /// A meal's protein for ✓P: 0.4 g per kg, rounded.
  public static func proteinMealThreshold(_ bodyKg: Double) -> Double { jsRound(bodyKg * proteinPerMealGPerKg) }

  public static func alcoholKcal(_ grams: Double) -> Double { grams * alcoholKcalPerG }

  /// "520 kcal, F 12, C 60, P 35", without fat "520 kcal, C 60, P 35": the
  /// Finnish label's order (Food plan step 1, 2026-11-13).
  public static func macroLine(_ m: Macros, withFat: Bool = true) -> String {
    "\(Format.metric(m.kcal)) kcal"
      + (withFat ? ", F \(Format.metric(m.fat))" : "")
      + ", C \(Format.metric(m.carbs)), P \(Format.metric(m.protein))"
  }
}
