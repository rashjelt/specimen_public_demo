// Food → Export (v7): the nutrition export for
// analysis elsewhere (AI, spreadsheets). Machine format on purpose: ISO
// dates, dot decimals, units in the keys. buildExport assembles the
// document; ExportText.swift writes it as JSON (keys in a fixed
// order) or CSV. Checked by ExportFixtureTests.
import Foundation

/// A logged item as the export reads it (a food_entry_items row).
public struct ExportItem: Sendable, Equatable {
  public let name: String
  public let grams: Double
  public let unit: String
  public let per100: Per100
  public let micros100: [Micro]
  public let abv: Double?
  public let substance: String?
  public let serving: Double?
  /// The brand it was logged with (2026-11-16); in the JSON only when set,
  /// so the fixtures' exports (which have none) still match.
  public var brand: String? = nil
  public init(
    name: String, grams: Double, unit: String, per100: Per100, micros100: [Micro], abv: Double?, substance: String?,
    serving: Double?, brand: String? = nil
  ) {
    self.name = name
    self.brand = brand
    self.grams = grams
    self.unit = unit
    self.per100 = per100
    self.micros100 = micros100
    self.abv = abv
    self.substance = substance
    self.serving = serving
  }
}

/// A logged meal (a food_entries row with its items).
public struct ExportEntry: Sendable, Equatable {
  public let day: String
  public let name: String
  public let eatenAt: String?
  public let createdAt: String
  public let fromSavedMeal: Bool
  public let routine: String?
  public let items: [ExportItem]
  public init(
    day: String, name: String, eatenAt: String?, createdAt: String, fromSavedMeal: Bool, routine: String?, items: [ExportItem]
  ) {
    self.day = day
    self.name = name
    self.eatenAt = eatenAt
    self.createdAt = createdAt
    self.fromSavedMeal = fromSavedMeal
    self.routine = routine
    self.items = items
  }
}

/// An oura_daily row's export fields.
public struct ExportOura: Sendable, Equatable {
  public var day: String
  public var steps, activeKcal, activityScore: Double?
  public var sleepScore, readiness, hrvAvg, lowestHr, totalSleepS, deepS, remS, efficiency: Double?
  public var bedtimeStart, bedtimeEnd: String?
  public init(day: String) { self.day = day }
}

/// An intake_entries row.
public struct ExportIntakeEntry: Sendable, Equatable {
  public let takenAt, substance, name: String
  public let dose: Double
  public let unit: String
  public let strength: Double?
  public let strengthUnit: String?
  /// Per unit.
  public let content: [Micro]
  public let routine: String?
  public init(
    takenAt: String, substance: String, name: String, dose: Double, unit: String, strength: Double?, strengthUnit: String?,
    content: [Micro], routine: String?
  ) {
    self.takenAt = takenAt
    self.substance = substance
    self.name = name
    self.dose = dose
    self.unit = unit
    self.strength = strength
    self.strengthUnit = strengthUnit
    self.content = content
    self.routine = routine
  }
}

/// A night out, resolved.
public struct ExportNightOutInput: Sendable, Equatable {
  public let day, startedAt: String
  public let endedAt, endSource: String?
  public let noSleep: Bool
  public init(day: String, startedAt: String, endedAt: String?, endSource: String?, noSleep: Bool) {
    self.day = day
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.endSource = endSource
    self.noSleep = noSleep
  }
}

/// A food day's evening.
public struct ExportNightAfter: Sendable, Equatable {
  public let marked: Bool
  public let sleepOnset: String?
  public let inputs: NightInputs
  public init(marked: Bool, sleepOnset: String?, inputs: NightInputs) {
    self.marked = marked
    self.sleepOnset = sleepOnset
    self.inputs = inputs
  }
}

public struct ExportTargets: Sendable, Equatable {
  public let dailyKcal, weeklyKcal, dailyProteinG: Double?
  public let deficitKcal: Double
  public init(dailyKcal: Double?, weeklyKcal: Double?, dailyProteinG: Double?, deficitKcal: Double) {
    self.dailyKcal = dailyKcal
    self.weeklyKcal = weeklyKcal
    self.dailyProteinG = dailyProteinG
    self.deficitKcal = deficitKcal
  }
}

public struct ExportInput: Sendable {
  public var from, to: String
  public var timeZone: TimeZone = FoodDay.timeZone
  public var targets: ExportTargets
  public var generatedAt = Date()
  public var oura: [ExportOura] = []
  /// Nil leaves the key out (Copy this meal as JSON).
  public var intake: [ExportIntakeEntry]?
  public var nightsOut: [ExportNightOutInput]?
  public var nightInputs: [String: ExportNightAfter] = [:]
  public var foodDayMarks: [FoodDayMarkRow] = []
  /// Days marked not logged in the range (`DayMarks`); a food one's day
  /// stays in the JSON but not in the summary, the screen or the CSV.
  public var dayMarks: [DayMarkRow] = []
  /// The half-life the nights' caffeine left at sleep onset used, named in the notes.
  public var caffeineHalfLifeH = CaffeineClearance.halfLifeHours
  public init(from: String, to: String, targets: ExportTargets) {
    self.from = from
    self.to = to
    self.targets = targets
  }
}

/// The document, as the JSON's ordered tree plus what the screen and the CSV read.
public struct ExportDoc: Sendable, Equatable {
  public struct Values: Sendable, Equatable {
    public let kcal, protein, carbs, fat: Double
    public let fiber: Double?
    /// Column name → amount, in the meal's order.
    public let micros: [(String, Double)]
    public static func == (a: Self, b: Self) -> Bool {
      a.kcal == b.kcal && a.protein == b.protein && a.carbs == b.carbs && a.fat == b.fat && a.fiber == b.fiber
        && a.micros.map(\.0) == b.micros.map(\.0) && a.micros.map(\.1) == b.micros.map(\.1)
    }
  }
  public struct Ingredient: Sendable, Equatable {
    public let name: String
    public let amount: Double
    public let unit: String
    public let values: Values
  }
  public struct Meal: Sendable, Equatable {
    public let name: String
    public let time: String?
    public let totals: Values
    public let ingredients: [Ingredient]
  }
  public struct Day: Sendable, Equatable {
    public let date, weekday: String
    public let firstMeal, lastMeal: String?
    public let eatingWindowMin: Double?
    public let totals: Values
    public let meals: [Meal]
  }
  public let daysLogged: Int
  public let avgKcal: Double
  public let days: [Day]
  public let json: JSONValue
}

public enum Export {
  public static let format = "health-app.nutrition-export.v7"
  static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

  /// Amounts (g/ml): 2 decimals.
  static func r2(_ x: Double) -> Double { jsRound(x * 100) / 100 }
  static func r1(_ x: Double) -> Double { jsRound(x * 10) / 10 }

  /// Column/key name with its unit: vitamin_c → "vitamin_c_mg"; custom
  /// nutrients carry their unit in the key ("x_lutein_mg" → "lutein_mg").
  public static func microColumn(_ m: Micro) -> String {
    m.key.hasPrefix("x_") ? String(m.key.dropFirst(2)) : "\(m.key)_\(Micros.unitSlug(m.unit))"
  }

  static let catalogueColumns: [String: Int] = {
    var out: [String: Int] = [:]
    for (i, d) in Micros.defs.enumerated() where out[microColumn(Micro(key: d.key, name: d.name, unit: d.unit, amount: 0))] == nil {
      out[microColumn(Micro(key: d.key, name: d.name, unit: d.unit, amount: 0))] = i
    }
    return out
  }()

  /// Object.fromEntries: a repeated key keeps its first place and its last value.
  static func microPairs(_ list: [Micro]) -> [(String, Double)] {
    var out: [(String, Double)] = []
    var at: [String: Int] = [:]
    for m in list {
      let k = microColumn(m)
      if let i = at[k] {
        out[i].1 = sig(m.amount)
      } else {
        at[k] = out.count
        out.append((k, sig(m.amount)))
      }
    }
    return out
  }

  static func values(_ m: Macros, _ micros: [Micro]) -> ExportDoc.Values {
    .init(
      kcal: sig(m.kcal), protein: sig(m.protein), carbs: sig(m.carbs), fat: sig(m.fat), fiber: m.fiber.map(sig),
      micros: microPairs(micros))
  }

  typealias Sum = (m: Macros, micros: [Micro])

  static func sumValues(_ list: [Sum]) -> Sum {
    (Nutrition.sumMacros(list.map(\.m)), Micros.merge(Micros.fillCombined(list.map(\.micros)).flatMap { $0 }))
  }

  static func hhmm(_ min: Double) -> String {
    let r = Int(jsRound(min))
    let m = ((r % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", m / 60, m % 60)
  }

  static func alcoholItem(_ i: ExportItem) -> AlcoholItem { AlcoholItem(grams: i.grams, unit: i.unit, abv: i.abv, serving: i.serving) }

  static func itemNutrients(_ i: ExportItem) -> Sum {
    (Nutrition.itemMacros(i.per100, grams: i.grams), Micros.scale(i.micros100, i.grams))
  }

  static func weekday(_ day: String) -> String {
    let n = WeightTrend.daysBetween("1970-01-04", day)  // a Sunday
    return weekdays[((n % 7) + 7) % 7]
  }
}
