// Step 5a: Substances' writes, the night out on the phone (its food day,
// End settling the night, the 3-hour end, delete) and the readout.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// 2026-11-07 22:00 in Helsinki (20:00Z); the night's 04:00 is 2026-11-08T02:00Z.
private let evening = Date(timeIntervalSince1970: 1_794_081_600)
private func at(_ iso: String) -> Date { Timestamp.parse(iso)! }

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func write<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T { try database.writer.write(update) }
private func count(_ database: LocalDatabase, _ table: String) throws -> Int {
  try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
}
private func night(_ database: LocalDatabase, _ id: String) throws -> Row {
  try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM nights WHERE id = ?", arguments: [id]) })
}
private func home(_ database: LocalDatabase, _ now: Date) throws -> SubstancesHome {
  try read(database) { try Readouts.substancesHome($0, now: now) }
}
private func day(_ database: LocalDatabase, _ id: String) throws -> String? {
  try read(database) { try String.fetchOne($0, sql: "SELECT day FROM food_entries WHERE id = ?", arguments: [id]) }
}

/// A beer, an espresso (calorie-free, 80 mg per cup) and pouches.
private func bar() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try write(database) { db in
    try insert(
      db, "foods",
      json: """
        [{"id":"beer","user_id":"\(user)","name":"Beer","kcal_100g":43,"protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,
          "fiber_100g":null,"default_grams":330,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"ml",
          "micros":[],"substance":"alcohol","abv":4.7,"serving":330,"kcal_auto":true}]
        """)
    try insert(
      db, "intake_products",
      json: """
        [{"id":"esp","user_id":"\(user)","substance":"caffeine","name":"Espresso","unit":"cup","default_dose":1,
          "content":[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":80}],"strength":80,"strength_unit":"mg",
          "archived":false,"position":0,"created_at":"2026-10-01T00:00:00+00:00","deleted_at":null},
         {"id":"zyn","user_id":"\(user)","substance":"nicotine","name":"ZYN","unit":"pouch","default_dose":1,
          "content":[{"key":"nicotine","name":"Nicotine","unit":"mg","amount":6}],"strength":6,"strength_unit":"mg",
          "archived":false,"position":1,"created_at":"2026-10-01T00:00:00+00:00","deleted_at":null}]
        """)
  }
  return database
}

@Suite struct IntakeLogTests {
  @Test func logsAnIntakeEntryAsTheWebDoes() throws {
    let database = try bar()
    let now = evening
    let espresso = try #require(try home(database, now).products.first { $0.id == "esp" })
    let id = try database.logIntake(product: espresso, at: "2026-11-07T19:30:00.000Z", now: now)
    let taken = try read(database) { try String.fetchOne($0, sql: "SELECT taken_at FROM intake_entries WHERE id = ?", arguments: [id]) }
    #expect(taken == "2026-11-07T19:30:00.000Z")
    let h = try home(database, now)
    let row = try #require(h.rows(from: h.from(now: now)).first)
    #expect(row.id == id)
    #expect(row.detail == "1 cup, 80 mg")
    #expect(h.count(product: "esp", from: h.from(now: now)) == 1)
  }

  @Test func refusesATimeFarAhead() throws {
    let database = try bar()
    let espresso = try #require(try home(database, evening).products.first { $0.id == "esp" })
    #expect(throws: InputError.self) { try database.logIntake(product: espresso, at: "2026-11-07T21:00:00.000Z", now: evening) }
  }

  @Test func removingALogDeletesIt() throws {
    let database = try bar()
    let pouch = try #require(try home(database, evening).products.first { $0.id == "zyn" })
    let id = try database.logIntake(product: pouch, at: "2026-11-07T20:00:00.000Z", now: evening)
    try database.removeLog(kind: .intake, id: id, now: evening)
    #expect(try count(database, "intake_entries") == 0)
    #expect(try home(database, evening).intakeLogs.isEmpty)
  }

  @Test func retimesAFoodLogOntoItsDay() throws {
    let database = try bar()
    let beer = try #require(try home(database, evening).foods.first { $0.id == "beer" })
    let id = try database.logExact(food: beer, at: "2026-11-07T19:00:00.000Z", day: "2026-11-07", now: evening)
    try database.setLogTime(kind: .food, id: id, at: "2026-11-07T18:15:00.000Z", day: "2026-11-07", now: evening)
    let logged = try #require(try home(database, evening).foodLogs.first { $0.id == id })
    #expect(logged.eatenAt == "2026-11-07T18:15:00.000Z")
    // A food log can't leave its day by a new time.
    #expect(throws: InputError.self) {
      try database.setLogTime(kind: .food, id: id, at: "2026-11-07T18:15:00.000Z", day: "2026-11-08", now: evening)
    }
  }
}

@Suite struct NightOutTests {
  @Test func aNightKeepsItsDayPast0400AndEndSettlesTheFood() throws {
    let database = try bar()
    let id = try database.startNight(now: evening)
    // Drinks every two hours keep it on (3 h without a log ends it).
    try write(database) { db in
      try insert(
        db, "food_entries",
        json: """
          [{"id":"d1","user_id":"\(user)","day":"2026-11-07","name":"Beer","meal_id":null,
            "eaten_at":"2026-11-07T21:30:00+00:00","created_at":"2026-11-07T21:30:00+00:00","routine":null},
           {"id":"d2","user_id":"\(user)","day":"2026-11-07","name":"Beer","meal_id":null,
            "eaten_at":"2026-11-07T23:30:00+00:00","created_at":"2026-11-07T23:30:00+00:00","routine":null},
           {"id":"d3","user_id":"\(user)","day":"2026-11-07","name":"Beer","meal_id":null,
            "eaten_at":"2026-11-08T01:30:00+00:00","created_at":"2026-11-08T01:30:00+00:00","routine":null}]
          """)
    }
    var h = try home(database, evening)
    #expect(h.isOn(now: evening))
    #expect(h.night?.row.day == "2026-11-07")

    // 04:30 in Helsinki still belongs to the night's day while it's on.
    let late = at("2026-11-08T02:30:00Z")
    let beer = try #require(h.foods.first { $0.id == "beer" })
    let lateDay = h.dayOf(epochMs(late), now: late)
    #expect(lateDay == "2026-11-07")
    let b2 = try database.logExact(food: beer, at: "2026-11-08T02:30:00.000Z", day: lateDay, now: late)
    // Food's default time runs on past 03:30 during the night.
    let windows = try home(database, late).windows(now: late)
    #expect(LocalDatabase.eatenAtFor(day: "2026-11-07", chosen: nil, now: late, nights: windows) == "2026-11-08T03:00:00.000Z")

    // A log made on the next day before the end, and one on the night's day after it (as another device could leave them).
    try write(database) { db in
      try insert(
        db, "food_entries",
        json: """
          [{"id":"early","user_id":"\(user)","day":"2026-11-08","name":"Kebab","meal_id":null,
            "eaten_at":"2026-11-08T02:15:00+00:00","created_at":"2026-11-08T02:15:00+00:00","routine":null},
           {"id":"after","user_id":"\(user)","day":"2026-11-07","name":"Breakfast","meal_id":null,
            "eaten_at":"2026-11-08T06:00:00+00:00","created_at":"2026-11-08T06:00:00+00:00","routine":null}]
          """)
    }
    let end = at("2026-11-08T03:00:00Z")
    try database.endNight(id: id, now: end)
    let ended = try night(database, id)
    #expect(ended["ended_at"] as String == "2026-11-08T03:00:00.000Z" && ended["end_at"] as String == "2026-11-08T03:00:00.000Z")
    #expect(ended["end_source"] as String == "tap")
    #expect(try day(database, "early") == "2026-11-07")
    #expect(try day(database, "after") == "2026-11-08")
    #expect(try day(database, b2) == "2026-11-07")
    h = try home(database, end)
    #expect(!h.isOn(now: end))
    #expect(h.resumable(now: end)?.source == "tap")
  }

  @Test func endsItselfThreeHoursAfterTheLastLogAndResumes() throws {
    let database = try bar()
    let id = try database.startNight(now: evening)
    let pouch = try #require(try home(database, evening).products.first { $0.id == "zyn" })
    try database.logIntake(product: pouch, at: "2026-11-07T21:00:00.000Z", now: evening.addingTimeInterval(3600))
    let still = at("2026-11-07T23:59:00Z")
    #expect(try home(database, still).isOn(now: still))
    let later = at("2026-11-08T00:01:00Z")
    let h = try home(database, later)
    #expect(!h.isOn(now: later))
    #expect(h.resumable(now: later)?.source == "auto")
    try database.resumeNight(id: id, now: later)
    #expect(try night(database, id)["resumed_at"] as String? == Stored.iso(later))
    #expect(try home(database, later).isOn(now: later))
  }

  @Test func deletingANightRemovesIt() throws {
    let database = try bar()
    try write(database) { db in
      try insert(
        db, "nights",
        json: """
          [{"id":"n1","user_id":"\(user)","day":"2026-11-07","started_at":"2026-11-07T20:00:00+00:00","ended_at":null,
            "resumed_at":null,"end_at":null,"end_source":null,"confirmed_at":null,"no_sleep":false,
            "created_at":"2026-11-07T20:00:00+00:00"}]
          """)
    }
    try database.deleteNight(id: "n1", now: evening)
    #expect(try count(database, "nights") == 0)
    #expect(try home(database, evening).night == nil)
  }
}

@Suite struct SubstanceLibraryTests {
  @Test func savesAProductAndRenamesItsLogs() throws {
    let database = try bar()
    let espresso = try #require(try home(database, evening).products.first { $0.id == "esp" })
    try database.logIntake(product: espresso, at: "2026-11-07T19:30:00.000Z", now: evening)
    try database.saveIntakeProduct(
      IntakeProductInput(id: "esp", substance: "caffeine", name: "Double espresso", unit: "cup", defaultDose: 1, strength: 120,
        strengthUnit: "mg"), now: evening)
    let h = try home(database, evening)
    #expect(h.products.first { $0.id == "esp" }?.content.first?.amount == 120)
    #expect(h.intakeLogs.first?.name == "Double espresso")
  }

  @Test func deletesAndRestores() throws {
    let database = try bar()
    try database.deleteSubstance(kind: "product", id: "zyn", now: evening)
    var lib = try read(database) { try Readouts.substanceLibrary($0) }
    #expect(lib.products.first { $0.id == "zyn" }?.archived == true)
    #expect(lib.deletedAt["zyn"] != nil)
    #expect(try home(database, evening).products.allSatisfy { $0.id != "zyn" })
    try database.restoreSubstance(kind: "product", id: "zyn", now: evening)
    lib = try read(database) { try Readouts.substanceLibrary($0) }
    #expect(lib.products.first { $0.id == "zyn" }?.archived == false)
    // The phone's trigger clears deleted_at, as the server's did.
    #expect(lib.deletedAt["zyn"] == nil)
  }

  @Test func aSupplementsSwitchesSaveAsTypedAndMarkItsNights() throws {
    let database = try bar()
    try database.saveIntakeProduct(
      IntakeProductInput(id: "stim", substance: "supplement", name: "Stimulant", unit: "dose", defaultDose: 1, strength: 10,
        strengthUnit: "mg"), now: evening)
    #expect(throws: InputError.self) {
      try database.setSupplementSwitches(
        kind: "product", id: "stim", affectsSleepHours: 24.5, halfLifeHours: nil, positive: false, inInsights: true, now: evening)
    }
    try database.setSupplementSwitches(
      kind: "product", id: "stim", affectsSleepHours: 15.5, halfLifeHours: nil, positive: false, inInsights: false, now: evening)
    let stim = try #require(try home(database, evening).products.first { $0.id == "stim" })
    #expect(stim.affectsSleepHours == 15.5 && !stim.inInsights)

    // A dose by its name is an exposure with the item's hours; others aren't.
    try database.logIntake(product: stim, at: "2026-11-07T06:00:00.000Z", now: evening)
    let exposures = try read(database) { try Readouts.exposures($0, since: "2026-11-07T00:00:00Z") }
    #expect(exposures.filter { $0.substance != nil }.map(\.hours) == [15.5])
    #expect(try read(database) { try Readouts.supplementSwitches($0) }.hidden == ["stimulant"])
  }

  @Test func aSupplementsHalfLifeAndEffectSaveAsTypedOrAreRefusedWithTheRowUnchanged() throws {
    let database = try bar()
    try database.saveIntakeProduct(
      IntakeProductInput(id: "stim", substance: "supplement", name: "Stimulant", unit: "dose", defaultDose: 1, strength: 100,
        strengthUnit: "mg"), now: evening)
    try database.setSupplementSwitches(
      kind: "product", id: "stim", affectsSleepHours: 9, halfLifeHours: 8.25, positive: true, inInsights: true, now: evening)
    let saved = { try #require(try home(database, evening).products.first { $0.id == "stim" }) }
    var stim = try saved()
    #expect(stim.affectsSleepHours == 9 && stim.halfLifeHours == 8.25 && stim.sleepEffect == "positive")
    let refused = #expect(throws: InputError.self) {
      try database.setSupplementSwitches(
        kind: "product", id: "stim", affectsSleepHours: 10, halfLifeHours: 100.5, positive: false, inInsights: false, now: evening)
    }
    #expect(refused?.description == "Half-life: more than 0, at most 100 h")
    #expect(try saved() == stim)
    // A later save of the item itself leaves its switches alone.
    try database.saveIntakeProduct(
      IntakeProductInput(id: "stim", substance: "supplement", name: "Stimulant", unit: "dose", defaultDose: 1, strength: 5,
        strengthUnit: "mg"), now: evening)
    stim = try saved()
    #expect(stim.affectsSleepHours == 9 && stim.halfLifeHours == 8.25 && stim.sleepEffect == "positive")
    try database.setSupplementSwitches(
      kind: "product", id: "stim", affectsSleepHours: nil, halfLifeHours: nil, positive: false, inInsights: true, now: evening)
    stim = try saved()
    #expect(stim.affectsSleepHours == nil && stim.halfLifeHours == nil && stim.sleepEffect == nil)
  }

  @Test func aNicotineProductsLateWithinSavesAsTypedOrIsRefusedWithTheRowUnchanged() throws {
    let database = try bar()
    let zyn = { (hours: Double?) in
      IntakeProductInput(
        id: "zyn", substance: "nicotine", name: "ZYN", unit: "pouch", defaultDose: 1, strength: 6, strengthUnit: "mg",
        lateWithinHours: hours)
    }
    let saved = { try #require(try home(database, evening).products.first { $0.id == "zyn" }) }
    #expect(try saved().affectsSleepHours == nil)
    try database.saveIntakeProduct(zyn(7.25), now: evening)
    let typed = try saved()
    #expect(typed.affectsSleepHours == 7.25)
    let refused = #expect(throws: InputError.self) { try database.saveIntakeProduct(zyn(25), now: evening) }
    #expect(refused?.description == "Hours: more than 0, at most 24")
    #expect(try saved() == typed)
    // Empty again: back to the default.
    try database.saveIntakeProduct(zyn(nil), now: evening)
    #expect(try saved().affectsSleepHours == nil)
    // Only nicotine has it on this save.
    #expect(throws: InputError.self) {
      try database.saveIntakeProduct(
        IntakeProductInput(
          id: "esp", substance: "caffeine", name: "Espresso", unit: "cup", defaultDose: 1, strength: 80, strengthUnit: "mg",
          lateWithinHours: 6), now: evening)
    }
  }

  @Test func theExposuresReadCaffeineNicotineHoursAndDoseCounts() throws {
    let database = try bar()
    try database.saveIntakeProduct(
      IntakeProductInput(id: "stim", substance: "supplement", name: "Stimulant", unit: "dose", defaultDose: 1, strength: 10,
        strengthUnit: "mg"), now: evening)
    try database.setSupplementSwitches(
      kind: "product", id: "stim", affectsSleepHours: 9, halfLifeHours: 8, positive: true, inInsights: true, now: evening)
    let products = try home(database, evening).products
    let espresso = try #require(products.first { $0.id == "esp" })
    let pouch = try #require(products.first { $0.id == "zyn" })
    let stim = try #require(products.first { $0.id == "stim" })
    // 18 h before the night's day starts: inside caffeine's 24 h look-back.
    try database.logIntake(product: espresso, at: "2026-11-06T06:00:00.000Z", now: evening)
    try database.logIntake(product: espresso, at: "2026-11-07T15:00:00.000Z", now: evening)
    try database.logIntake(product: pouch, at: "2026-11-07T16:00:00.000Z", now: evening)
    let gone = try database.logIntake(product: pouch, at: "2026-11-07T17:00:00.000Z", now: evening)
    let dose = try database.logIntake(product: stim, at: "2026-11-07T08:00:00.000Z", now: evening)
    try write(database) { db in
      // Nicotine's Late within and two doses at once come with step 2's forms; set here as saved.
      try db.execute(sql: "UPDATE intake_products SET affects_sleep_hours = 9 WHERE id = 'zyn'")
      try db.execute(sql: "UPDATE intake_entries SET dose = 2 WHERE id = ?", arguments: [dose])
      try db.execute(sql: "UPDATE intake_entries SET product_id = NULL WHERE id = ?", arguments: [gone])
    }
    let exposures = try read(database) { try Readouts.exposures($0, since: "2026-11-07T00:00:00Z") }
    #expect(exposures.filter { $0.caffeineMg > 0 }.map(\.caffeineMg) == [80, 80])
    // Its product's 9 h; a log whose product is gone: the default.
    #expect(exposures.filter { $0.nicotine > 0 }.map(\.hours) == [9, Marks.nicotineHours])
    let item = try #require(exposures.first { $0.substance != nil })
    // The item's half-life and effect as saved on its edit card.
    #expect(item.doses == 2 && item.hours == 9 && item.halfLifeHours == 8 && item.effect == .positive)
  }

  @Test func savesADrinkWithItsAutoCalories() throws {
    let database = try bar()
    let kcal = Alcohol.drinkKcal100(abv: 5.2, carbs: 3)
    try database.saveSubstanceFood(
      SubstanceFoodInput(
        id: "lonkero", substance: "alcohol", name: "Lonkero", serving: 330, abv: 5.2, kcal100: kcal, kcalAuto: true, protein100: 0,
        carbs100: 3, fat100: 0, micros: []), now: evening)
    let drink = try #require(try home(database, evening).foods.first { $0.id == "lonkero" })
    #expect(drink.abv == 5.2 && drink.serving == 330 && drink.kcalAuto)
  }

  @Test func abvAndStrengthKeepTheirDecimalsAndMoreAreRefused() throws {
    let database = try bar()
    let drink = { (abv: Double) in
      SubstanceFoodInput(
        id: "lonkero", substance: "alcohol", name: "Lonkero", serving: 330, abv: abv, kcal100: 50, kcalAuto: false, protein100: 0,
        carbs100: 3, fat100: 0, micros: [])
    }
    let pill = { (strength: Double) in
      IntakeProductInput(
        id: "d3", substance: "supplement", name: "Vitamin D", unit: Intake.doseUnit, defaultDose: 1, strength: strength,
        strengthUnit: "µg")
    }
    #expect(throws: InputError.self) { try database.saveSubstanceFood(drink(4.755), now: evening) }
    #expect(throws: InputError.self) { try database.saveIntakeProduct(pill(0.1255), now: evening) }
    #expect(try count(database, "foods") == 1 && count(database, "intake_products") == 2)
    try database.saveSubstanceFood(drink(4.75), now: evening)
    try database.saveIntakeProduct(pill(0.125), now: evening)
    let h = try home(database, evening)
    #expect(h.foods.first { $0.id == "lonkero" }?.abv == 4.75)
    #expect(h.products.first { $0.id == "d3" }?.strength == 0.125)
  }

  @Test func anIntakeDoseTakesTwoDecimalsAndMoreIsRefused() throws {
    let database = try bar()
    let espresso = try #require(try home(database, evening).products.first { $0.id == "esp" })
    #expect(throws: InputError.self) { try database.logIntake(product: espresso, at: "2026-11-07T19:30:00.000Z", dose: 1.255, now: evening) }
    #expect(throws: InputError.self) {
      try database.saveIntakeProduct(
        IntakeProductInput(id: "pill", substance: "caffeine", name: "Pill", unit: "mg", defaultDose: 100.005, strength: nil, strengthUnit: nil),
        now: evening)
    }
    #expect(try count(database, "intake_entries") == 0 && count(database, "intake_products") == 2)
    let id = try database.logIntake(product: espresso, at: "2026-11-07T19:30:00.000Z", dose: 1.25, now: evening)
    #expect(try read(database) { try Double.fetchOne($0, sql: "SELECT dose FROM intake_entries WHERE id = ?", arguments: [id]) } == 1.25)
  }

  // Typed values saved as typed (docs/audit-save-failures-plan.md step 3):
  // a supplement dose's weight still takes at most 2 decimals (refused, not
  // rounded); every amount is kept as typed.
  @Test func aSupplementDoseTakesTwoDecimalsAmountsAreKeptAsTyped() throws {
    let database = try bar()
    let oil = { (serving: Double) in
      SubstanceFoodInput(
        id: "oil", substance: "supplement", name: "Fish oil", serving: serving, abv: nil, kcal100: 857.1, kcalAuto: false,
        protein100: 0, carbs100: 0, fat100: 92.9, micros: [])
    }
    #expect(throws: InputError.self) { try database.saveSubstanceFood(oil(1.436), now: evening) }
    #expect(try count(database, "foods") == 1)
    try database.saveSubstanceFood(oil(1.43), now: evening)
    try database.saveSubstanceFood(
      SubstanceFoodInput(
        id: "beer", substance: "alcohol", name: "Beer", serving: 330.25, abv: 4.7, kcal100: 43, kcalAuto: true, protein100: 0.5,
        carbs100: 3.6, fat100: 0, micros: []), now: evening)
    try database.saveSubstanceFood(
      SubstanceFoodInput(
        id: "cola", substance: "caffeine", name: "Cola", serving: 333.33, abv: nil, kcal100: 42.37, kcalAuto: false, protein100: 0,
        carbs100: 10.6, fat100: 0, micros: []), now: evening)
    let servings = try read(database) {
      try Row.fetchAll($0, sql: "SELECT id, serving, default_grams, kcal_100g FROM foods ORDER BY id").map {
        [$0["id"] as String: [$0["serving"] as Double, $0["default_grams"] as Double, $0["kcal_100g"] as Double]]
      }
    }
    #expect(servings == [["beer": [330.25, 330.25, 43]], ["cola": [333.33, 333.33, 42.37]], ["oil": [1.43, 1.43, 857.1]]])

    let entry = try database.logEntry(
      day: "2026-11-07", name: "Evening", mealId: nil,
      items: [MealItemInput(foodId: "oil", grams: 1.436), MealItemInput(foodId: "beer", grams: 330.25)], now: evening)
    let grams = try read(database) {
      try Double.fetchAll($0, sql: "SELECT grams FROM food_entry_items WHERE entry_id = ? ORDER BY position", arguments: [entry])
    }
    #expect(grams == [1.436, 330.25])
    // A sip is kept as typed, not rounded to nothing; only 0 is refused.
    let sip = try database.logEntry(
      day: "2026-11-07", name: "Sip", mealId: nil, items: [MealItemInput(foodId: "beer", grams: 0.04)], now: evening)
    #expect(
      try read(database) { try Double.fetchOne($0, sql: "SELECT grams FROM food_entry_items WHERE entry_id = ?", arguments: [sip]) }
        == 0.04)
    #expect(throws: InputError.self) {
      try database.logEntry(day: "2026-11-07", name: "None", mealId: nil, items: [MealItemInput(foodId: "beer", grams: 0)], now: evening)
    }
  }

  @Test func aFoodsAmountsAndALabelsDefaultAndServingAreKeptAsTyped() throws {
    let items = try FoodChecks.items([MealItemInput(foodId: "oats", grams: 12.34), MealItemInput(foodId: "oil", grams: 1.436)])
    #expect(items.map(\.grams) == [12.34, 1.436])
    let label = try FoodChecks.label(
      FoodLabel(
        name: "Oats", per100: Per100(kcal: 372.5, protein: 13.15, carbs: 58.7, fat: 7, fiber: 10.1), defaultGrams: 42.75,
        serving: 37.45))
    #expect(label.default_grams == 42.75 && label.serving == 37.45 && label.kcal_100g == 372.5 && label.protein_100g == 13.15)
    let supplement = try FoodChecks.label(
      FoodLabel(
        name: "Oil", per100: Per100(kcal: 857.1, protein: 0, carbs: 0, fat: 92.9, fiber: nil), defaultGrams: 2.86,
        substance: "supplement", serving: 1.43))
    #expect(supplement.default_grams == 2.86 && supplement.serving == 1.43)
  }
}
