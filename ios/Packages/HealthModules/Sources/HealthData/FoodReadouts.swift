// Food's readout (step 4a), read from the local database only: the
// library (ingredients, saved meals), every logged entry with its item
// snapshots, the targets, the fasting-day answers, the
// trend weight for g/kg, the day's supplements for Micronutrients and the
// two settings Food reads (µ?, Log alcohol on Substances).
import Foundation
import GRDB
import HealthCore
import Synchronization

public struct FoodItem: Sendable, Equatable, Identifiable {
  public let id: String
  public let name: String
  public let unit: String
  public let per100: Per100
  public let defaultGrams: Double?
  public let archived: Bool
  /// Per 100 g/ml, in English (Micros.canonical, as getFoods).
  public let micros: [Micro]
  public let substance: String?
  public let abv: Double?
  public let serving: Double?
  public let kcalAuto: Bool
  /// A mix's ingredients and grams as saved (Food plan step 2c), else nil.
  public var recipe: [RecipeItem]? = nil
  /// The product's barcode as scanned, and "openfoodfacts" on a food made
  /// from a fetch (Food plan step 3).
  public var barcode: String? = nil
  public var catalogSource: String? = nil
  /// The brand (2026-11-16).
  public var brand: String? = nil
  /// A supplement's switches (2026-11-21): Affects sleep and recovery's
  /// hours (nil = off) and Show in Insights.
  public var affectsSleepHours: Double? = nil
  public var inInsights = true
  /// Under Affects sleep (2026-11-25): the half-life in hours (nil = none)
  /// and the effect (nil = negative, or "positive").
  public var halfLifeHours: Double? = nil
  public var sleepEffect: String? = nil

  public var names: FoodName { FoodName(name, brand: brand) }
  /// "Name (Brand)", as one-line places show it.
  public var title: String { names.title }

  public var microsCovered: Bool { Micros.covered(micros, substance: substance) }
}

public struct SavedMeal: Sendable, Equatable, Identifiable {
  public struct Item: Sendable, Equatable, Identifiable {
    public let id: String
    public let foodId: String
    public let grams: Double
  }
  public let id: String
  public let name: String
  public let archived: Bool
  public let items: [Item]
}

public struct LoggedItem: Sendable, Equatable, Identifiable {
  public let id: String
  public let foodId: String?
  public let name: String
  public let grams: Double
  public let per100: Per100
  public let unit: String
  public let micros100: [Micro]
  public let abv: Double?
  public let substance: String?
  public let serving: Double?
  /// The brand it was logged with, like `name` (2026-11-16).
  public var brand: String? = nil

  public var names: FoodName { FoodName(name, brand: brand) }
  public var title: String { names.title }

  var tag: MealTagItem { MealTagItem(abv: abv, substance: substance) }
  var alcohol: AlcoholItem { AlcoholItem(grams: grams, unit: unit, abv: abv, serving: serving) }
  public var microsCovered: Bool { Micros.covered(micros100, substance: substance) }
}

public struct LoggedEntry: Sendable, Equatable, Identifiable {
  public let id: String
  public let day: String
  public let name: String
  public let mealId: String?
  public let eatenAt: String?
  public let createdAt: String
  public let routine: String?
  public let items: [LoggedItem]

  /// Only drinks, caffeine foods or supplement foods.
  public var isNonMeal: Bool { Nutrition.isNonMealEntry(items.map(\.tag)) }
  public var nonMealTag: String? { Nutrition.nonMealKind(items.map(\.tag)) }
  public var macros: Macros { Nutrition.entryMacros(items.map { .init(grams: $0.grams, per100: $0.per100) }) }

  /// The entry in the shape the nutrition math reads.
  public var entryLike: EntryLike {
    EntryLike(
      day: day, eatenAt: eatenAt, items: items.map { .init(grams: $0.grams, per100: $0.per100) }, notMeal: isNonMeal,
      alcoholG: Alcohol.itemsAlcoholG(items.map(\.alcohol)))
  }

  /// The label a food shows while this entry is edited, by the rule
  /// `writeEntryItems` saves with: the entry's own item for that food (a
  /// log kept by "Only new logs" keeps the label it was logged with), else
  /// the food's current label; so the editor's Total is what Save keeps.
  public func editLabel(foodId: String?, food: FoodItem?) -> EditLabel? {
    if let foodId, let i = items.last(where: { $0.foodId == foodId }) { return EditLabel(i) }
    return food.map(EditLabel.init)
  }
}

/// What the meal editor shows of an ingredient's label (`editLabel`).
public struct EditLabel: Sendable, Equatable {
  public let names: FoodName
  public let per100: Per100
  public let unit: String
  public let micros: [Micro]
  public let substance: String?

  public init(_ i: LoggedItem) { (names, per100, unit, micros, substance) = (i.names, i.per100, i.unit, i.micros100, i.substance) }
  public init(_ f: FoodItem) { (names, per100, unit, micros, substance) = (f.names, f.per100, f.unit, f.micros, f.substance) }
}

public struct FoodTargets: Sendable, Equatable {
  public let dailyKcal: Int?
  public let dailyProteinG: Int?
  /// kcal below maintenance; negative = a surplus above it, 0 = maintain.
  public let deficitKcal: Int
  /// Calorie goal's default deficit (HealthCore's one constant).
  public static let defaultDeficit = Int(Energy.defaultDeficit)
  /// Largest deficit, and largest surplus, either way (MAX_DEFICIT).
  public static let maxDeficit = 1000
}

/// Everything Food's screens need, recomputed after any change.
public struct FoodHome: Sendable, Equatable {
  /// The food day now: rolls over at 04:00, unless a night out is on
  /// (then the night's day runs on).
  public let today: String
  /// A night out is on and its day is `today`: no 03:30 cap on meal times.
  public let nightOn: Bool
  /// Every night out as a food-day window (logging works out the day and
  /// the default meal time with them).
  public let nights: [NightWindow]
  public let entries: [LoggedEntry]
  /// All ingredients, archived ones included (old meals still resolve).
  public let foods: [FoodItem]
  public let meals: [SavedMeal]
  public let targets: FoodTargets
  public let marks: [FoodDayMarkRow]
  /// Days marked not logged (`local_day_marks`); `foodMarked` are the food
  /// ones, left out of `days`' counting.
  public let dayMarks: [DayMarkRow]
  public let foodMarked: Set<String>
  public let trendKg: Double?
  public let showMicrosMissing: Bool
  public let alcoholOnSubstances: Bool
  /// Per food day, each logged supplement's (and calorie-free caffeine's)
  /// nutrients, named for where a nutrient came from.
  public let supplements: [String: [NamedMicros]]
  /// The calorie goal (maintenance − deficit + the day's activity).
  public let goal: FoodGoal
  /// The profile's sex, for the week's fibre aim (`Nnr.fibreAimText`).
  public let sex: Sex?

  public struct NamedMicros: Sendable, Equatable {
    public let name: String
    public let micros: [Micro]
  }

  public func food(_ id: String?) -> FoodItem? { id.flatMap { i in foods.first { $0.id == i } } }

  /// The days summed (DayMarks.countedDays) with the fasting answers and the
  /// food marks: a marked day keeps its totals but isn't logged. Worked
  /// out once with the readout, off the main thread: as a computed property
  /// every redraw of Food, and every key typed in a meal, summed the whole
  /// history again (2026-11-12).
  public let days: [String: DaySummary]
  /// How often each saved meal and each ingredient was logged.
  public let mealUse: [String: Int]
  public let foodUse: [String: Int]

  /// Most-used first (what you eat daily floats to the top), then by name.
  public var useCounts: (meals: [String: Int], foods: [String: Int]) { (mealUse, foodUse) }

  /// The day's micronutrients with the foods and supplements that gave
  /// them, amounts above zero. Opening the card on Food used to work these
  /// out inside the tap (Food plan step 1, 2026-11-13): now today's come
  /// with the readout, off the main thread, and another day's once on its
  /// first look; redraws and taps reuse them until the next readout.
  public func micros(_ day: String) -> [MicroWithSources] {
    if let known = microsByDay.days.withLock({ $0[day] }) { return known }
    let list = Self.micros(entries.filter { $0.day == day }, supplements: supplements[day] ?? [])
    microsByDay.days.withLock { $0[day] = list }
    return list
  }

  /// A food's name with its brand, "Name (Brand)" (2026-11-16).
  static func micros(_ entries: [LoggedEntry], supplements: [NamedMicros]) -> [MicroWithSources] {
    Micros.sources(
      entries.flatMap(\.items).map { (name: $0.title, micros: Micros.scale($0.micros100, $0.grams)) },
      others: supplements.map { (name: $0.name, micros: $0.micros) }
    ).filter { $0.micro.amount > 0 }
  }

  /// One readout's worked-out days. Always equal: it only holds what
  /// `entries` and `supplements` give, and those are compared.
  final class DayMicros: Sendable, Equatable {
    let days = Mutex<[String: [MicroWithSources]]>([:])
    static func == (a: DayMicros, b: DayMicros) -> Bool { true }
  }
  private let microsByDay = DayMicros()

  init(
    today: String, nightOn: Bool, nights: [NightWindow], entries: [LoggedEntry], foods: [FoodItem], meals: [SavedMeal],
    targets: FoodTargets, marks: [FoodDayMarkRow], dayMarks: [DayMarkRow], trendKg: Double?, showMicrosMissing: Bool,
    alcoholOnSubstances: Bool, supplements: [String: [NamedMicros]], goal: FoodGoal, sex: Sex?
  ) {
    self.today = today
    self.nightOn = nightOn
    self.nights = nights
    self.entries = entries
    self.foods = foods
    self.meals = meals
    self.targets = targets
    self.marks = marks
    self.dayMarks = dayMarks
    foodMarked = DayMarks.foodDays(dayMarks)
    self.trendKg = trendKg
    self.showMicrosMissing = showMicrosMissing
    self.alcoholOnSubstances = alcoholOnSubstances
    self.supplements = supplements
    self.goal = goal
    self.sex = sex
    days = DayMarks.countedDays(entries.map(\.entryLike), fasted: Nutrition.fastedDays(marks), foodMarked: foodMarked)
    var mealUse: [String: Int] = [:]
    var foodUse: [String: Int] = [:]
    for e in entries {
      if let m = e.mealId { mealUse[m, default: 0] += 1 }
      for i in e.items { if let f = i.foodId { foodUse[f, default: 0] += 1 } }
    }
    self.mealUse = mealUse
    self.foodUse = foodUse
    _ = micros(today)
  }
}

extension Readouts {
  public func foodHome() -> Values<FoodHome> {
    let now = now
    return observeValue { db in try Self.foodHome(db, now: now()) }
  }

  /// Parsed lists by their stored text. A logged item carries its label's
  /// list, so the same text repeats in every meal the ingredient is in, and
  /// parsing each again was most of Food's and Today's readout (270 of
  /// 335 ms on 1 800 logged items, 2026-11-12). The same text always gives
  /// the same list, so nothing here can go stale.
  private static let parsedMicros = Mutex<[String: [Micro]]>([:])

  /// A jsonb micronutrient list → typed, in English.
  static func microList(_ text: String?) -> [Micro] {
    guard let text else { return [] }
    if let known = parsedMicros.withLock({ $0[text] }) { return known }
    let list = parseMicroList(text)
    parsedMicros.withLock {
      // Far more texts than a library has labels: start over, not grow.
      if $0.count >= 4096 { $0.removeAll(keepingCapacity: true) }
      $0[text] = list
    }
    return list
  }

  private static func parseMicroList(_ text: String) -> [Micro] {
    guard let data = text.data(using: .utf8),
      let array = try? JSONSerialization.jsonObject(with: data) as? [Any]
    else { return [] }
    let list = array.compactMap { v -> Micro? in
      guard let m = v as? [String: Any], let key = m["key"] else { return nil }
      func str(_ x: Any?) -> String { x.map { "\($0)" } ?? "undefined" }
      let amount: Double = (m["amount"] as? NSNumber)?.doubleValue ?? Double(str(m["amount"])) ?? .nan
      // The source (Food plan step 2a) travels with its value, kept as saved.
      return Micro(key: str(key), name: str(m["name"]), unit: str(m["unit"]), amount: amount, source: m["source"] as? String)
    }
    return Micros.canonical(list)
  }

  static func per100(_ r: Row, suffix: String = "_100g") -> Per100 {
    Per100(
      kcal: r["kcal\(suffix)"], protein: r["protein\(suffix)"], carbs: r["carbs\(suffix)"], fat: r["fat\(suffix)"],
      fiber: r["fiber\(suffix)"])
  }

  /// The library's foods by name; `filter` (SQL) keeps only some, so a
  /// screen that needs a few doesn't read and build every food.
  static func foodItems(_ db: Database, where filter: String = "1", arguments: StatementArguments = []) throws -> [FoodItem] {
    try Row.fetchAll(db, sql: "SELECT * FROM foods WHERE \(filter) ORDER BY name", arguments: arguments).map { r in
      FoodItem(
        id: r["id"], name: r["name"], unit: r["unit"] ?? "g", per100: per100(r), defaultGrams: r["default_grams"],
        archived: r["archived"], micros: microList(r["micros"]), substance: r["substance"], abv: r["abv"],
        serving: r["serving"], kcalAuto: r["kcal_auto"],
        recipe: (r["recipe"] as String?).flatMap { try? JSONDecoder().decode([RecipeItem].self, from: Data($0.utf8)) },
        barcode: r["barcode"], catalogSource: r["catalog_source"], brand: r["brand"],
        affectsSleepHours: num(r, "affects_sleep_hours"), inInsights: r["in_insights"],
        halfLifeHours: num(r, "half_life_hours"), sleepEffect: r["sleep_effect"])
    }
  }

  static func savedMeals(_ db: Database) throws -> [SavedMeal] {
    var items: [String: [SavedMeal.Item]] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT id, meal_id, food_id, grams FROM meal_items ORDER BY position, id") {
      items[r["meal_id"], default: []].append(.init(id: r["id"], foodId: r["food_id"], grams: r["grams"]))
    }
    return try Row.fetchAll(db, sql: "SELECT id, name, archived FROM meals ORDER BY name").map { r in
      let id: String = r["id"]
      return SavedMeal(id: id, name: r["name"], archived: r["archived"], items: items[id] ?? [])
    }
  }

  static func loggedEntries(_ db: Database) throws -> [LoggedEntry] {
    var items: [String: [LoggedItem]] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT * FROM food_entry_items ORDER BY position, id") {
      items[r["entry_id"], default: []].append(
        LoggedItem(
          id: r["id"], foodId: r["food_id"], name: r["name"], grams: r["grams"], per100: per100(r), unit: r["unit"] ?? "g",
          micros100: microList(r["micros_100"]), abv: r["abv"], substance: r["substance"], serving: r["serving"],
          brand: r["brand"]))
    }
    return try Row.fetchAll(db, sql: "SELECT * FROM food_entries ORDER BY julianday(created_at), id").map { r in
      let id: String = r["id"]
      return LoggedEntry(
        id: id, day: r["day"], name: r["name"], mealId: r["meal_id"], eatenAt: r["eaten_at"], createdAt: r["created_at"],
        routine: r["routine"], items: items[id] ?? [])
    }
  }

  static func foodTargets(_ db: Database) throws -> FoodTargets {
    let r = try Row.fetchOne(db, sql: "SELECT daily_kcal, daily_protein_g, deficit_kcal FROM nutrition_targets LIMIT 1")
    return FoodTargets(
      dailyKcal: r?["daily_kcal"], dailyProteinG: r?["daily_protein_g"],
      deficitKcal: (r?["deficit_kcal"] as Int?) ?? FoodTargets.defaultDeficit)
  }

  static func trendKg(_ db: Database) throws -> Double? {
    let counted = try Row.fetchAll(db, sql: "SELECT measured_at, kg FROM body_weights").compactMap { r -> (measuredAt: Date, kg: Double)? in
      let at: String = r["measured_at"]
      return Timestamp.parse(at).map { ($0, r["kg"]) }
    }
    return WeightTrend.points(counted).last?.trend
  }

  static func foodHome(_ db: Database, now: Date) throws -> FoodHome {
    let marks = try Row.fetchAll(db, sql: "SELECT day, status FROM food_day_marks ORDER BY day").map {
      FoodDayMarkRow(day: $0["day"], status: ($0["status"] as String) == "fasted" ? .fasted : .notLogged)
    }
    let profile = try Row.fetchOne(db, sql: "SELECT show_micros_missing, alcohol_on_substances FROM profile LIMIT 1")
    let nightsOut = try nightsOut(db, now: now)
    let windows = NightsOut.windows(nightsOut)
    var supplements: [String: [FoodHome.NamedMicros]] = [:]
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT name, substance, dose, content, taken_at FROM intake_entries
        WHERE substance IN ('supplement', 'caffeine') ORDER BY julianday(taken_at), id
        """)
    {
      let micros = Micros.intakeMicros([(substance: r["substance"], dose: r["dose"], content: microList(r["content"]))])
      guard !micros.isEmpty, let at = Timestamp.parse(r["taken_at"]) else { continue }
      supplements[NightsOut.foodDayOf(epochMs(at), windows), default: []].append(.init(name: r["name"], micros: micros))
    }
    let today = NightsOut.foodDayOf(epochMs(now), windows)
    let nightOn = nightsOut.contains { $0.end == nil && $0.row.day == today }
    let entries = try loggedEntries(db)
    let targets = try foodTargets(db)
    let goal = try foodGoal(db, today: today, entries: entries, marks: marks, targets: targets, now: now)
    return FoodHome(
      today: today, nightOn: nightOn, nights: windows, entries: entries, foods: try foodItems(db), meals: try savedMeals(db),
      targets: targets, marks: marks, dayMarks: try dayMarks(db), trendKg: try trendKg(db),
      showMicrosMissing: (profile?["show_micros_missing"] as Bool?) ?? false,
      alcoholOnSubstances: (profile?["alcohol_on_substances"] as Bool?) ?? false, supplements: supplements, goal: goal,
      sex: try profileBasics(db).sex)
  }
}

extension LocalDatabase {
  /// A scan's own food (Food plan step 3): the library's food with this
  /// barcode, by the phone's index, so it works offline. One deleted to
  /// Deleted ingredients comes only when no other has the code.
  public func food(barcode: String) throws -> FoodItem? {
    guard OpenFoodFacts.isBarcode(barcode) else { return nil }
    let found = try writer.read { db in try Readouts.foodItems(db, where: "barcode = ?", arguments: [barcode]) }
    return found.first { !$0.archived } ?? found.first
  }
}
