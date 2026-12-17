// Step 4a: Food's writes and its readout.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let user = "00000000-0000-0000-0000-000000000001"

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func write<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T { try database.writer.write(update) }
private func home(_ database: LocalDatabase) throws -> FoodHome { try read(database) { try Readouts.foodHome($0, now: now) } }

/// Oats (with micros) and a beer, one logged breakfast with a kept serving,
/// a saved meal, two weigh-ins and a vitamin D tablet.
func kitchen() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try write(database) { db in
    try insert(
      db, "foods",
      json: """
        [{"id":"oats","user_id":"\(user)","name":"Oats","kcal_100g":370,"protein_100g":13,"carbs_100g":60,"fat_100g":7,
          "fiber_100g":10,"default_grams":60,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
          "micros":[{"key":"iron","name":"Rautaa","unit":"mg","amount":4.2}],"substance":null,"abv":null,"serving":null,
          "kcal_auto":false},
         {"id":"beer","user_id":"\(user)","name":"Beer","kcal_100g":43,"protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,
          "fiber_100g":null,"default_grams":330,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"ml",
          "micros":[],"substance":"alcohol","abv":4.7,"serving":500,"kcal_auto":true}]
        """)
    try insert(
      db, "food_entries",
      json: """
        [{"id":"e1","user_id":"\(user)","day":"2026-11-07","name":"Breakfast","meal_id":null,
          "eaten_at":"2026-11-07T06:00:00+00:00","created_at":"2026-11-07T06:05:00+00:00","routine":null},
         {"id":"e2","user_id":"\(user)","day":"2026-11-07","name":"Beer","meal_id":null,
          "eaten_at":"2026-11-07T18:00:00+00:00","created_at":"2026-11-07T18:00:00+00:00","routine":null}]
        """)
    try insert(
      db, "food_entry_items",
      json: """
        [{"id":"i1","user_id":"\(user)","entry_id":"e1","food_id":"oats","position":0,"name":"Oats","grams":80,"kcal_100g":370,
          "protein_100g":13,"carbs_100g":60,"fat_100g":7,"fiber_100g":10,"unit":"g",
          "micros_100":[{"key":"iron","name":"Iron","unit":"mg","amount":4.2}],"abv":null,"substance":null,"serving":null},
         {"id":"i2","user_id":"\(user)","entry_id":"e2","food_id":"beer","position":0,"name":"Beer","grams":660,"kcal_100g":43,
          "protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,"fiber_100g":null,"unit":"ml","micros_100":[],"abv":4.7,
          "substance":"alcohol","serving":330}]
        """)
    try insert(
      db, "meals",
      json: #"[{"id":"m1","user_id":"\#(user)","name":"Porridge","archived":false,"created_at":"2026-10-01T00:00:00+00:00"}]"#)
    try insert(
      db, "meal_items",
      json: #"[{"id":"mi1","user_id":"\#(user)","meal_id":"m1","food_id":"oats","position":0,"grams":60}]"#)
    try insert(
      db, "body_weights",
      json: """
        [{"id":"w1","user_id":"\(user)","measured_at":"2026-11-01T06:00:00+00:00","kg":80,"source":"manual","created_at":"2026-11-01T06:00:00+00:00"},
         {"id":"w2","user_id":"\(user)","measured_at":"2026-11-06T06:00:00+00:00","kg":80,"source":"manual","created_at":"2026-11-06T06:00:00+00:00"}]
        """)
    try insert(
      db, "intake_entries",
      json: """
        [{"id":"d1","user_id":"\(user)","product_id":null,"name":"Vitamin D","substance":"supplement","dose":1,"unit":"dose",
          "content":[{"key":"vitamin_d","name":"Vitamin D","unit":"µg","amount":50}],"taken_at":"2026-11-07T07:00:00+00:00",
          "created_at":"2026-11-07T07:00:00+00:00"}]
        """)
  }
  return database
}

@Suite struct FoodReadoutTests {
  @Test func readsTheDayWithSnapshotsMicrosAndTheTrendWeight() throws {
    let food = try home(try kitchen())
    #expect(food.today == "2026-11-07")
    #expect(food.entries.map(\.id) == ["e1", "e2"])
    #expect(food.entries[1].isNonMeal)
    #expect(food.entries[1].nonMealTag == "drink")
    // Finnish names are read in English (Micros.canonical).
    #expect(food.food("oats")?.micros.first?.name == "Iron")
    #expect(food.trendKg == 80)
    #expect(food.supplements["2026-11-07"]?.first?.name == "Vitamin D")
    let day = try #require(food.days["2026-11-07"])
    #expect(abs(day.totals.kcal - (80 * 3.7 + 660 * 0.43)) < 1e-9)
    #expect(food.targets.deficitKcal == FoodTargets.defaultDeficit)
    // The day's micronutrients: oats' iron for 80 g and the tablet's vitamin D.
    let micros = food.micros("2026-11-07")
    #expect(micros.map(\.micro.key) == ["vitamin_d", "iron"])
    #expect(micros.map { $0.sources.map(\.name) } == [["Vitamin D"], ["Oats"]])
    #expect(abs(micros[1].micro.amount - 4.2 * 0.8) < 1e-9)
    #expect(food.micros("2026-11-06").isEmpty)
  }
}

@Suite struct LogEntryTests {
  @Test func logsWithThePhonesIdsAndTheLabelsSnapshot() throws {
    let database = try kitchen()
    let id = try database.logEntry(
      day: "2026-11-07", name: " Porridge ", mealId: "m1", items: [MealItemInput(id: "n1", foodId: "oats", grams: 75)], now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM food_entries WHERE id = ?", arguments: [id]) })
    // Today's food day: the next :00 or :30 after logging + 15 min (23:35 → 23:30).
    #expect(row["eaten_at"] as String == "2026-11-07T21:30:00.000Z" && row["created_at"] as String == "2026-11-07T21:20:00.000Z")
    #expect(row["name"] as String == "Porridge" && row["meal_id"] as String == "m1")
    let food = try home(database)
    let logged = try #require(food.entries.first { $0.id == id })
    #expect(logged.items.map(\.id) == ["n1"])
    #expect(logged.items.map(\.name) == ["Oats"])
    #expect(logged.items.first?.micros100.first?.name == "Iron")
    // write_food_entry_items sets the ingredient's default amount.
    #expect(food.food("oats")?.defaultGrams == 75)
  }

  @Test func aPastDayHasNoMealTime() throws {
    let database = try kitchen()
    let id = try database.logEntry(day: "2026-11-05", name: "Oats", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 50)], now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT eaten_at FROM food_entries WHERE id = ?", arguments: [id]) } == nil)
  }

  @Test func aChosenTimeIsRoundedToTheHalfHour() {
    let chosen = Date(timeIntervalSince1970: 1_794_068_000)  // 16:13:20Z = 18:13 in Helsinki
    #expect(LocalDatabase.eatenAtFor(day: "2026-11-07", chosen: chosen, now: now) == "2026-11-07T16:00:00.000Z")
  }

  @Test func logAndSaveAsMealSavesBoth() throws {
    let database = try kitchen()
    try database.logEntry(
      day: "2026-11-07", name: "Big oats", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 120)], saveAsMeal: true,
      now: now)
    let food = try home(database)
    let meal = try #require(food.meals.first { $0.name == "Big oats" })
    #expect(meal.items.map(\.grams) == [120])
    #expect(food.entries.last?.mealId == meal.id)
  }

  @Test func nothingToLogIsRefused() throws {
    let database = try kitchen()
    #expect(throws: InputError.self) { try database.logEntry(day: "2026-11-07", name: "x", mealId: nil, items: [], now: now) }
    #expect(throws: InputError.self) {
      try database.logEntry(day: "2026-11-07", name: "x", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 0)], now: now)
    }
  }
}

@Suite struct EditEntryTests {
  @Test func anEditKeepsTheLoggedServing() throws {
    let database = try kitchen()
    try database.updateEntry(id: "e2", name: "Beers", items: [MealItemInput(id: "i2", foodId: "beer", grams: 990)], now: now)
    let beer = try #require(try home(database).entries.first { $0.id == "e2" })
    // Logged as 330 ml servings, kept (the ingredient now says 500).
    #expect(beer.items.first?.serving == 330 && beer.items.first?.grams == 990)
    #expect(beer.name == "Beers")
  }

  @Test func noItemsLeftDeletesIt() throws {
    let database = try kitchen()
    try database.updateEntry(id: "e1", name: "Breakfast", items: [], now: now)
    #expect(try home(database).entries.map(\.id) == ["e2"])
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM food_entry_items WHERE entry_id = 'e1'") } == 0)
  }

  @Test func deletingALogRemovesItAndItsItems() throws {
    let database = try kitchen()
    let id = try database.logEntry(day: "2026-11-07", name: "Oats", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 50)], now: now)
    try database.deleteEntry(id: id, now: now)
    #expect(!(try home(database)).entries.contains { $0.id == id })
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM food_entry_items WHERE entry_id = ?", arguments: [id]) } == 0)
  }

  @Test func aMealTimeMustBeInItsDay() throws {
    let database = try kitchen()
    #expect(throws: InputError.self) { try database.setEatenAt(id: "e1", eatenAt: "2026-11-09T10:00:00.000Z", now: now) }
    try database.setEatenAt(id: "e1", eatenAt: "2026-11-07T07:30:00.000Z", now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT eaten_at FROM food_entries WHERE id = 'e1'") } == "2026-11-07T07:30:00.000Z")
    try database.setEatenAt(id: "e1", eatenAt: nil, now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT eaten_at FROM food_entries WHERE id = 'e1'") } == nil)
  }
}

@Suite struct IngredientTests {
  @Test func anEditRefreshesLoggedLabels() throws {
    let database = try kitchen()
    try database.updateFood(
      id: "oats",
      label: FoodLabel(
        name: "Rolled oats", per100: Per100(kcal: 372, protein: 13.5, carbs: 59, fat: 7, fiber: nil), defaultGrams: 60,
        micros: [Micro(key: "iron", name: "Iron", unit: "mg", amount: 4)]), now: now)
    #expect(try read(database) { try Double.fetchOne($0, sql: "SELECT fiber_100g FROM foods WHERE id = 'oats'") } == nil)
    let food = try home(database)
    let logged = try #require(food.entries.first { $0.id == "e1" })
    #expect(logged.items.first?.name == "Rolled oats")
    #expect(logged.items.first?.grams == 80)
    #expect(logged.items.first?.per100.kcal == 372)
  }

  /// Food plan step 2a: each value's source is saved, read back, and
  /// reaches the logs a label refresh copies.
  @Test func eachValuesSourceIsSavedAndReadBack() throws {
    let database = try kitchen()
    let micros = [
      Micro(key: "iron", name: "Iron", unit: "mg", amount: 4.1, source: "fineli:11005"),
      Micro(key: "zinc", name: "Zinc", unit: "mg", amount: 2, source: "entered"),
      Micro(key: "copper", name: "Copper", unit: "mg", amount: 0.3),
    ]
    try database.updateFood(
      id: "oats", label: FoodLabel(name: "Oats", per100: Per100(kcal: 370, protein: 13, carbs: 60, fat: 7, fiber: 10), micros: micros),
      now: now)
    let text = try #require(try read(database) { try String.fetchOne($0, sql: "SELECT micros FROM foods WHERE id = 'oats'") })
    #expect(text.contains(#""source":"fineli:11005""#))
    #expect(!text.contains(#""source":null"#))
    let food = try home(database)
    #expect(Set(try #require(food.food("oats")).micros) == Set(micros))
    let logged = try #require(food.entries.first { $0.id == "e1" }?.items.first)
    #expect(logged.micros100.first { $0.key == "iron" }?.source == "fineli:11005")
  }

  /// Food plan step 2c: a mix's recipe is kept on the phone and read back
  /// exactly; a save without one clears it.
  @Test func aMixsRecipeIsSavedAndReadBack() throws {
    let database = try kitchen()
    let recipe = [RecipeItem(code: "110", grams: 45.25, typed: true), RecipeItem(code: "30", grams: 1.2)]
    let label = FoodLabel(name: "Oats", per100: Per100(kcal: 370, protein: 13, carbs: 60, fat: 7, fiber: 10), recipe: recipe)
    try database.updateFood(id: "oats", label: label, now: now)
    let stored = try #require(try read(database) { try String.fetchOne($0, sql: "SELECT recipe FROM foods WHERE id = 'oats'") })
    #expect(stored.hasPrefix(#"[{"fineli":"110","grams":45.25,"typed":true}"#))
    #expect(try home(database).food("oats")?.recipe == recipe)
    var plain = label
    plain.recipe = nil
    try database.updateFood(id: "oats", label: plain, now: now)
    #expect(try home(database).food("oats")?.recipe == nil)
    var bad = label
    bad.recipe = [RecipeItem(code: "110", grams: -1)]
    #expect(throws: InputError.self) { try database.updateFood(id: "oats", label: bad, now: now) }
  }

  /// Food plan step 3: the barcode and source are kept on the phone, a
  /// scan finds the food by its barcode offline, a drink's save keeps
  /// them, and a bad code is refused.
  @Test func aBarcodeIsSavedFoundAndKept() throws {
    let database = try kitchen()
    let per100 = Per100(kcal: 40, protein: 0, carbs: 10, fat: 0, fiber: nil)
    let label = FoodLabel(
      name: "Test drink", per100: per100, barcode: "00012345",
      catalogSource: "openfoodfacts")
    let id = try database.createFood(label, now: now)
    let found = try #require(try database.food(barcode: "00012345"))
    #expect(found.id == id && found.barcode == "00012345" && found.catalogSource == "openfoodfacts")
    #expect(try database.food(barcode: "00012346") == nil)
    #expect(try database.food(barcode: "0001' OR '1'='1") == nil)
    try database.saveSubstanceFood(
      SubstanceFoodInput(
        id: id, substance: "caffeine", name: "Test drink", serving: 330, abv: nil, kcal100: 40, kcalAuto: false, protein100: 0,
        carbs100: 10, fat100: 0, micros: []), now: now)
    #expect(try database.food(barcode: "00012345")?.catalogSource == "openfoodfacts")
    // A plain save without them clears them, as on the server.
    try database.updateFood(id: id, label: FoodLabel(name: "Test drink", per100: per100), now: now)
    #expect(try database.food(barcode: "00012345") == nil)
    for bad in ["1234567", "123456789012345", "0001234a"] {
      var l = label
      l.barcode = bad
      #expect(throws: InputError.self) { try database.updateFood(id: id, label: l, now: now) }
    }
    var other = label
    other.catalog_source = "web"
    #expect(throws: InputError.self) { try database.updateFood(id: id, label: other, now: now) }
    let indexed = try read(database) { try Row.fetchAll($0, sql: "PRAGMA index_list(foods)").map { $0["name"] as String } }
    #expect(indexed.contains("foods_barcode"))
  }

  @Test func aNewSupplementFoodGoesOnNoList() throws {
    let database = try kitchen()
    let id = try database.createFood(
      FoodLabel(name: "Fish oil", per100: Per100(kcal: 900, protein: 0, carbs: 0, fat: 100, fiber: nil), substance: "supplement"),
      now: now)
    let routine = try read(database) {
      try Row.fetchAll($0, sql: "SELECT routine, food_id FROM intake_routine_items").map { ($0["routine"] as String, $0["food_id"] as String) }
    }
    #expect(routine.count == 1)
    #expect(routine.first?.0 == "none")
    #expect(routine.first?.1 == id)
    #expect(try home(database).food(id)?.microsCovered == true)
  }

  @Test func outOfRangeLabelsAreRefused() throws {
    let database = try kitchen()
    #expect(throws: InputError.self) {
      try database.createFood(FoodLabel(name: "", per100: Per100(kcal: 1, protein: 0, carbs: 0, fat: 0, fiber: nil)), now: now)
    }
    #expect(throws: InputError.self) {
      try database.createFood(FoodLabel(name: "x", per100: Per100(kcal: 20_000, protein: 0, carbs: 0, fat: 0, fiber: nil)), now: now)
    }
  }

  @Test func hideAndRestore() throws {
    let database = try kitchen()
    try database.setFoodArchived(id: "oats", archived: true, now: now)
    try database.setMealArchived(id: "m1", archived: true, now: now)
    let food = try home(database)
    #expect(food.food("oats")?.archived == true)
    #expect(food.meals.first?.archived == true)
  }
}

@Suite struct GoalsAndMarksTests {
  @Test func targetsSaveTheDeficitAsEnteredAndClearTheWeeklyOverride() throws {
    let database = try kitchen()
    try database.saveTargets(TargetsInput(dailyKcal: nil, dailyProteinG: 150, deficitKcal: 1000), now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM nutrition_targets") })
    #expect(row["weekly_kcal"] as Int? == nil && row["daily_kcal"] as Int? == nil)
    let targets = try home(database).targets
    #expect(targets.deficitKcal == 1000)
    #expect(targets.dailyProteinG == 150)
  }

  @Test func aSurplusIsANegativeDeficitAndOver1000EitherWayIsRefusedNotClamped() throws {
    let database = try kitchen()
    try database.saveTargets(TargetsInput(dailyKcal: nil, dailyProteinG: 150, deficitKcal: -250), now: now)
    #expect(try home(database).targets.deficitKcal == -250)
    for bad in [-1001, 1001, -1500] {
      #expect(throws: (any Error).self) {
        try database.saveTargets(TargetsInput(dailyKcal: nil, dailyProteinG: 150, deficitKcal: bad), now: now)
      }
    }
    #expect(try home(database).targets.deficitKcal == -250)
  }

  @Test func aFastingDayCountsAsLoggedAndClearingDeletesIt() throws {
    let database = try kitchen()
    try database.setFoodDayMark(day: "2026-11-06", status: .fasted, now: now)
    var food = try home(database)
    #expect(food.days["2026-11-06"]?.fasted == true)
    try database.setFoodDayMark(day: "2026-11-06", status: nil, now: now)
    food = try home(database)
    #expect(food.marks.isEmpty)
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM food_day_marks") } == 0)
  }
}
