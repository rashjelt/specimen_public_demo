// The demo's own items, saved through the app's writes on its first day:
// foods from the bundled food tables (Fineli, DemoMenu.swift), drinks,
// caffeine, nicotine and supplements, the gym templates from the built-in
// exercise list, the profile, the goals and the supplement lists.
import Foundation
import GRDB
import HealthCore

struct DemoLibrary {
  /// Food id by `DemoFood.key`, and each food's kcal and protein per gram.
  var foods: [String: String] = [:]
  var per100: [String: Per100] = [:]
  /// The night-out drinks, in `DemoLibrary.drinks`' order.
  var drinks: [FoodItem] = []
  var coffee: IntakeProduct!
  var energy: IntakeProduct!
  var pouch: IntakeProduct!
  var cigarette: IntakeProduct!
  var vitaminD: IntakeProduct!
  var creatine: IntakeProduct!
  var multivitamin: IntakeProduct!
  var magnesium: IntakeProduct!
  var melatonin: IntakeProduct!
  /// Template id and its exercises (id, lift) by template name.
  var templates: [String: (id: String, lifts: [(id: String, lift: DemoLift)])] = [:]
  var breakfastMeal: String?

  static var foods: [DemoFood] { DemoMenu.foods }

  /// Each food's values by `DemoFood.key`: the macros from Fineli, the
  /// micronutrients filled as the ingredient form fills a Fineli and a USDA
  /// pick, Fineli first and the USDA food for what Fineli lacks (Fineli lists one amino
  /// acid, tryptophan, so the others showed empty until 2026-11-29).
  static func tableFoods(_ tables: FoodTablesFile) throws -> [String: (per100: Per100, micros: [Micro])] {
    var out: [String: (per100: Per100, micros: [Micro])] = [:]
    for f in foods {
      guard let t = try tables.food(.fineli, code: f.code) else {
        throw DemoError(description: "Fineli \(f.code) (\(f.name)) isn't in the food tables")
      }
      var picks: [FoodTable: TableFood] = [.fineli: t]
      if let code = f.usda {
        guard let u = try tables.food(.usda, code: code) else {
          throw DemoError(description: "USDA \(code) (\(f.name)) isn't in the food tables")
        }
        picks[.usda] = u
      }
      let per100 = Per100(
        kcal: t.macro(.kcal) ?? 0, protein: t.macro(.protein) ?? 0, carbs: t.macro(.carbs) ?? 0, fat: t.macro(.fat) ?? 0,
        fiber: t.macro(.fiber))
      out[f.key] = (per100, FoodTables.fill([], picks: picks))
    }
    return out
  }

  /// The night-out drinks, mixed within a night: cider and white wine with
  /// Fineli's kcal, protein and carbs per 100 ml (939 sweet cider 4.7 %, 925
  /// dry white wine), her gin long drink as before.
  static let drinks = [
    SubstanceFoodInput(
      substance: "alcohol", name: "Cider", serving: 330, abv: 4.7, kcal100: 51, kcalAuto: false, protein100: 0.31,
      carbs100: 5.5, fat100: 0, micros: []),
    SubstanceFoodInput(
      substance: "alcohol", name: "Gin long drink", serving: 330, abv: 5.5, kcal100: 50, kcalAuto: false, protein100: 0,
      carbs100: 7, fat100: 0, micros: []),
    SubstanceFoodInput(
      substance: "alcohol", name: "White wine", serving: 120, abv: 12.5, kcal100: 69, kcalAuto: false, protein100: 0.31,
      carbs100: 0.6, fat100: 0, micros: []),
  ]

  /// A drink's kcal and alcohol (g) for its serving.
  static func serving(_ d: SubstanceFoodInput) -> (kcal: Double, alcoholG: Double) {
    (d.serving * d.kcal_100g / 100, Alcohol.itemAlcoholG(AlcoholItem(grams: d.serving, unit: "ml", abv: d.abv, serving: d.serving)))
  }

  static let coffeeMg = 100.0
  static let energyDrinkMg = 160.0
  /// Minutes into the day: the AM list ends and the PM list starts.
  static let listsSwitchAt = 14 * 60

  /// Saves everything the year's logs use, at `now` (the year's first day).
  static func make(
    _ p: DemoProfile, in db: LocalDatabase, table: [String: (per100: Per100, micros: [Micro])],
    today: String, now: Date
  ) throws -> DemoLibrary {
    var lib = DemoLibrary()
    for f in foods {
      let t = table[f.key]!
      lib.foods[f.key] = try db.createFood(FoodLabel(name: f.name, per100: t.per100, micros: t.micros), now: now)
      lib.per100[f.key] = t.per100
    }
    for d in drinks { try db.saveSubstanceFood(d, now: now) }
    func product(_ input: IntakeProductInput) throws -> IntakeProduct {
      try db.saveIntakeProduct(input, now: now)
      return try db.writer.read { try Readouts.intakeProducts($0) }.first { $0.id == input.id }!
    }
    lib.coffee = try product(
      IntakeProductInput(substance: "caffeine", name: "Coffee", unit: "cup", defaultDose: 1, strength: coffeeMg, strengthUnit: "mg"))
    lib.energy = try product(
      IntakeProductInput(
        substance: "caffeine", name: "Energy drink", unit: "can", defaultDose: 1, strength: energyDrinkMg, strengthUnit: "mg"))
    lib.pouch = try product(
      IntakeProductInput(
        substance: "nicotine", name: "Nicotine pouch", unit: "pouch", defaultDose: 1, strength: 6, strengthUnit: "mg"))
    lib.cigarette = try product(
      IntakeProductInput(
        substance: "nicotine", name: "Cigarettes", unit: "cigarette", defaultDose: 1, strength: 1, strengthUnit: "mg"))
    func supplement(_ name: String, _ strength: Double, _ unit: String) throws -> IntakeProduct {
      try product(
        IntakeProductInput(
          substance: "supplement", name: name, unit: Intake.doseUnit, defaultDose: 1, strength: strength, strengthUnit: unit))
    }
    lib.vitaminD = try supplement("Vitamin D", 50, "µg")
    lib.creatine = try supplement("Creatine", 5, "g")
    // Fineli lists no biotin or B5 for any food and leaves B12 and molybdenum
    // out of many plant foods, so without this Micronutrient intake showed
    // them as "not enough data" (2026-11-29; B5 now also comes from the
    // foods' USDA links, biotin from no table). Its label per tablet, made up;
    // a plain multivitamin since 2026-11-29 (a "Hair and nails" tablet looked
    // odd), without the selenium, niacin, riboflavin and iodine her last week
    // is meant to be short of.
    lib.multivitamin = try product(
      IntakeProductInput(
        substance: "supplement", name: "Multivitamin", unit: Intake.doseUnit, defaultDose: 1, strength: nil,
        strengthUnit: nil,
        label: [
          Micro(key: "biotin", name: "Biotin (B7)", unit: "µg", amount: 100),
          Micro(key: "pantothenic_acid", name: "Pantothenic acid (B5)", unit: "mg", amount: 12),
          Micro(key: "vitamin_b12", name: "Vitamin B12", unit: "µg", amount: 10),
          Micro(key: "molybdenum", name: "Molybdenum", unit: "µg", amount: 50),
          Micro(key: "zinc", name: "Zinc", unit: "mg", amount: 5),
          Micro(key: "vitamin_c", name: "Vitamin C", unit: "mg", amount: 40),
        ]))
    // Under the 250 mg upper level for supplements, which 300 passed on
    // the 7 days she took it every evening (2026-11-29).
    lib.magnesium = try supplement("Magnesium", 200, "mg")
    lib.melatonin = try supplement("Melatonin", 1, "mg")
    // A sleep aid, so its nights show "Sleep aid taken" on Today's card.
    try db.setSupplementSwitches(
      kind: "product", id: lib.melatonin.id, affectsSleepHours: 10, halfLifeHours: nil, positive: true, inInsights: true, now: now)
    // Creatine and the multivitamin stay on the AM list but out of Insights;
    // their other switches as they were.
    for c in [lib.creatine!, lib.multivitamin!] {
      try db.setSupplementSwitches(
        kind: "product", id: c.id, affectsSleepHours: c.affectsSleepHours, halfLifeHours: c.halfLifeHours,
        positive: c.sleepEffect == LoggedInput.positiveSleepEffect, inInsights: false, now: now)
    }
    let items = try db.writer.read { try Readouts.foodItems($0) }
    lib.drinks = drinks.map { d in items.first { $0.id == d.id }! }

    try db.setRoutineItems(
      routine: "am",
      items: [lib.vitaminD, lib.creatine, lib.multivitamin].enumerated().map {
        RoutineItem(id: UUID().uuidString.lowercased(), routine: "am", position: $0, ref: .product($1.id))
      }, now: now)
    try db.setRoutineItems(
      routine: "pm",
      items: [RoutineItem(id: UUID().uuidString.lowercased(), routine: "pm", position: 0, ref: .product(lib.magnesium.id))],
      now: now)

    // Born `age` years and 120 days before today.
    let born = FoodDay.addDays(today, -(p.age * 365 + p.age / 4 + 120))
    try db.saveProfile(sex: p.sex.rawValue, birthDate: born, heightCm: p.heightCm, now: now)
    // AM until 14:00, PM from 14:00: Today always shows a supplement list,
    // and today's are left unticked for whoever tries the demo.
    try db.saveTodayLists(amUntil: Self.listsSwitchAt, pmFrom: Self.listsSwitchAt, now: now)

    var exercises: [String: String] = [:]
    for (i, t) in p.templates.enumerated() {
      // Gym lists templates by when they were made: a minute apart, so they
      // show in this order (made at the same moment, their random ids decided).
      let id = try db.createTemplate(name: t.name, now: now.addingTimeInterval(Double(i) * 60))
      var lifts: [(id: String, lift: DemoLift)] = []
      for lift in t.lifts {
        let name = ExerciseCatalog.movements.first { $0.name == lift.movement }!.name(with: lift.equipment)
        let numbers =
          lift.main
          ? TemplateNumbers(targetSets: lift.sets, repLow: lift.reps, repHigh: lift.reps + 2)
          : TemplateNumbers(targetSets: lift.sets, repLow: lift.reps - 2, repHigh: lift.reps + 2)
        if let existing = exercises[name] {
          try db.addToTemplate(id, exerciseId: existing, numbers: numbers, now: now)
          lifts.append((existing, lift))
          continue
        }
        let m = ExerciseCatalog.movements.first { $0.name == lift.movement }!
        let e = NewExercise(
          name: name, muscleGroup: m.primary, secondaryMuscles: m.secondary, equipment: lift.equipment,
          incrementKg: Equipment.step(lift.equipment))
        try db.addExerciseToTemplate(templateId: id, exercise: e, numbers: numbers, now: now)
        exercises[name] = e.id
        lifts.append((e.id, lift))
      }
      lib.templates[t.name] = (id, lifts)
    }
    let porridge = Self.porridge.items.map { MealItemInput(foodId: lib.foods[$0.0]!, grams: $0.1) }
    let meal = UUID().uuidString.lowercased()
    try db.saveMeal(id: meal, name: Self.porridge.name, items: porridge, now: now)
    lib.breakfastMeal = meal
    return lib
  }

  /// The saved breakfast meal (Food → Meals).
  static var porridge: DemoDish { DemoMenu.breakfasts[0] }
}

public struct DemoError: LocalizedError, CustomStringConvertible {
  public let description: String
  public init(description: String) { self.description = description }
  public var errorDescription: String? { description }
}
