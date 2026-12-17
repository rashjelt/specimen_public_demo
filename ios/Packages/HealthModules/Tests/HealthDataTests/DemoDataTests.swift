// Demo mode keeps up with the app (docs/demo-mode-plan.md): her year is
// made through the app's own writes; every synced table gets demo
// rows unless it's on the list below with its reason; every write is
// "saved"; and it's made in a few seconds. A new table or kind of log fails
// here until the demo has a few made-up rows of it (HealthData/Demo/).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

/// Synced tables the demo leaves empty, and why.
private let emptyInDemo: [String: String] = [
  "workouts": "recorded workouts come from the Watch (and the ring); the demo's gym is logged in Specimen",
  "watch_readings": "the Watch only (Apple Health isn't used in the demo)",
  "health_daily": "Apple Health only, not used in the demo",
  "sleep_segments": "nothing writes it since the web app's removal",
  "hrv_samples": "nothing writes it since the web app's removal",
  "resting_hr": "nothing writes it since the web app's removal",
  "oura_documents": "Oura's records as it sent them; the demo's ring days are made up, not fetched",
  "runs": "Run is hidden in the app; she doesn't run",
  "daily_goals": "kept by the app each time Today or Food is opened",
  "meal_suggestions": "recorded when a meal suggestion is taken or declined on Food",
  "intake_routine_schedules": "she takes her supplements daily",
  "foods_history": "kept by the phone when a food's label is edited; she doesn't edit one",
  "intake_products_history": "kept by the phone when an item's label is edited; she doesn't edit one",
  "progress_photos": "the demo has no progress photos",
  "photo_settings": "the demo has no progress photos",
]

private let appFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("HealthApp")
private let foodTables = try! FoodTablesFile(path: appFolder.appendingPathComponent("FoodTables.sqlite").path)

/// Sat 21.11.2026 14:00 Helsinki.
private let now = Timestamp.parse("2026-11-21T12:00:00Z")!

private func demo() throws -> LocalDatabase {
  let database = try LocalDatabase(userId: Demo.userId, writer: DatabaseQueue())
  try Demo.fill(database, foodTables: foodTables, now: now)
  return database
}

@Suite struct DemoDataTests {
  @Test func everySyncedTableHasDemoRows() throws {
    // The fill's own CPU time (ThreadCPU.swift).
    let run = try timed {
      let database = try LocalDatabase(userId: Demo.userId, writer: DatabaseQueue())
      try Demo.fill(database, foodTables: foodTables, now: now)
      return database
    }
    let database = run.value
    #expect(run.cpuMs < 20_000, "the demo took \(Int(run.cpuMs)) ms CPU (\(Int(run.wallMs)) ms wall)")
    try database.writer.read { db in
      for table in MirrorSchema.tables {
        let rows = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table.name.quotedDatabaseIdentifier)") ?? 0
        if let reason = emptyInDemo[table.name] {
          #expect(rows == 0, "\(table.name) is on the empty list (\(reason)) but has \(rows) rows")
        } else {
          #expect(rows > 0, "\(table.name) has no demo rows: add a few in HealthData/Demo/, or put it on the empty list with why")
        }
      }
    }
    for name in emptyInDemo.keys { #expect(MirrorSchema.table(name) != nil, "\(name) is no longer a synced table") }
    // The phone-only day marks: one day for food, one for food and substances.
    #expect(
      try database.dayMarks().map { "\($0.food) \($0.substances)" }.sorted() == ["true false", "true true"],
      "local_day_marks needs its demo rows")
    // No rows for the phone-only Watch tables (local_watch_*, the made
    // exercises' ids among them): the demo never takes a Watch workout.
  }

  /// Her habits as docs/demo-mode-plan.md describes them (2026-11-28): the
  /// counts a wrong draw or a wrong food could get wrong while the app still
  /// looks fine.
  @Test func herYearIsAsPlanned() throws {
    let table = try DemoLibrary.tableFoods(foodTables)
    let per100 = table.mapValues(\.per100)
    let year = DemoYear(
      .woman, today: FoodDay.foodDayKey(now), now: now, per100: per100, drinks: DemoLibrary.drinks.map(DemoLibrary.serving))
    let days = year.days.dropLast()
    let outs = days.filter { $0.night != nil }
    // 2–9 drinks; 7–9 only a few nights a year (2026-11-29), out on Fridays as well as Saturdays.
    let counts = outs.map { $0.night!.drinks.count }
    #expect(counts.allSatisfy { (2...9).contains($0) })
    let big = counts.filter { $0 >= 7 }.count
    #expect((1...10).contains(big), "\(big) nights of 7–9 drinks")
    // Every night out in bed by 03:30.
    for d in outs {
      #expect(d.bedMs - epochMs(FoodDay.instant(d.day, 0, 0)) <= DemoYear.latestBedMinute * 60_000, "\(d.day): in bed after 03:30")
    }
    let fridays = outs.filter { FoodDay.weekdayIndex($0.day) == 4 }.count
    #expect((0.2...0.5).contains(Double(fridays) / Double(outs.count)), "\(fridays) of \(outs.count) nights out on a Friday")
    // Wine with a weekday dinner about once a week, 1–3 glasses, never on a
    // night out. By hand: 1 in 5 of about 240 weekday evenings without a
    // night out, a cold or the trip ≈ 48, and 2 on the trip.
    let wine = days.filter { !$0.dinnerDrinks.isEmpty }
    #expect((32...66).contains(wine.count) && wine.allSatisfy { $0.night == nil }, "\(wine.count) dinners with wine")
    #expect(wine.allSatisfy { (1...3).contains($0.dinnerDrinks.count) })
    // Her routine broken now and then: two colds and a week away without the gym.
    let life = DemoLife(days: year.days.map(\.day))
    #expect(life.colds.count == 2 && life.trip.count >= 6)
    #expect(year.days.filter { life.trip.contains($0.index) || $0.ill > 0 }.allSatisfy { $0.gym == nil && $0.night == nil })
    // No dark chocolate before 13 or twice a day, and no snack twice a day.
    for d in days {
      let names = d.meals.map(\.name)
      #expect(Set(names).count == names.count, "\(d.day): a meal twice")
      let midnight = epochMs(FoodDay.instant(d.day, 0, 0))
      #expect(d.meals.allSatisfy { $0.name != DemoMenu.chocolate.name || $0.at - midnight >= 13 * 3_600_000 }, "\(d.day): chocolate before 13")
    }
    // A day's food stays within reason; a drinking day eats a little less than her usual.
    func eaten(_ d: DemoDay) -> Double { d.meals.reduce(0) { $0 + $1.items.reduce(0) { $0 + per100[$1.key]!.kcal * $1.grams / 100 } } }
    let odd = days.filter { !(900...2900).contains(eaten($0)) }.map { "\($0.day) \(Int(eaten($0))) kcal \($0.meals.count) meals" }
    #expect(odd.isEmpty, "a day's food out of range: \(odd)")
    let outFood = outs.map(eaten).reduce(0, +) / Double(outs.count)
    let usual = days.filter { $0.night == nil }.map(eaten).reduce(0, +) / Double(days.count - outs.count)
    #expect((0.8...1.0).contains(outFood / usual), "a night out's food \(outFood) against \(usual)")
    // Nothing logged before she wakes, a late morning after a night out included,
    // and at least 6 h in bed after one.
    for d in days {
      let logs = d.coffee + d.energy + d.pouches + d.meals.map(\.at) + [d.bloodPressure?.at, d.supplementsAm].compactMap { $0 }
      #expect(logs.allSatisfy { $0 > d.wakeMs }, "\(d.day): a log before waking")
    }
    for (a, b) in zip(days, days.dropFirst()) where a.night != nil {
      #expect(b.wakeMs - a.bedMs > 6 * 3_600_000, "\(a.day): under 6 h in bed after a night out")
    }
    // Cigarettes only on nights out, on about 1 in 3, 1–4 of them.
    #expect(days.allSatisfy { $0.night != nil || $0.cigarettes.isEmpty })
    let smoked = outs.filter { !$0.cigarettes.isEmpty }
    #expect(smoked.allSatisfy { (1...4).contains($0.cigarettes.count) })
    #expect((0.15...0.5).contains(Double(smoked.count) / Double(outs.count)), "\(smoked.count) of \(outs.count) nights out")
    // Melatonin on about 6 in 30 ordinary nights, never on a night out.
    let ordinary = days.filter { $0.night == nil }
    let melatonin = Double(ordinary.filter { $0.melatonin != nil }.count) / Double(ordinary.count)
    #expect((0.13...0.27).contains(melatonin), "melatonin on \(melatonin) of ordinary nights")
    #expect(outs.allSatisfy { $0.melatonin == nil })
    // Her supplements skipped often enough for Insights to compare: the
    // morning ones on about 3 days in 4, the evening one on about 7 in 10.
    let am = Double(days.filter { $0.supplementsAm != nil }.count) / Double(days.count)
    let pm = Double(days.filter { $0.supplementsPm != nil }.count) / Double(days.count)
    #expect((0.68...0.82).contains(am), "morning supplements on \(am) of days")
    #expect((0.63...0.77).contains(pm), "evening supplement on \(pm) of days")
    // Last evening is an ordinary one, so Today's night card has no line
    // about it: no night out, nicotine, melatonin, late caffeine or late
    // meal, and her supplements taken.
    let last = try #require(days.last)
    let lastNight = year.inputs(last)
    #expect(last.night == nil && last.pouches.isEmpty && last.cigarettes.isEmpty && last.melatonin == nil)
    #expect(last.supplementsAm != nil && last.supplementsPm != nil)
    #expect(lastNight.eveningPouches == 0 && !lastNight.lateMeal)
    #expect(lastNight.caffeineLeftMg < 50, "\(lastNight.caffeineLeftMg) mg of caffeine left last night")
    // Dairy on 2–3 days a week, fish about once.
    let dairyDishes: Set<String> = [DemoMenu.dairyBreakfast.name, DemoMenu.dairyMain.name, DemoMenu.dairySnack.name]
    func perWeek(_ n: Int) -> Double { Double(n) / Double(days.count) * 7 }
    let dairy = perWeek(days.filter { $0.meals.contains { dairyDishes.contains($0.name) } }.count)
    let fish = perWeek(days.filter { $0.meals.contains { $0.name == DemoMenu.fishMain.name } }.count)
    #expect((1.5...3.5).contains(dairy), "dairy on \(dairy) days a week")
    #expect((0.6...1.4).contains(fish), "fish on \(fish) days a week")
    // The 120 g protein goal roughly met on most days.
    let protein = days.map { d in d.meals.reduce(0) { $0 + $1.items.reduce(0) { $0 + per100[$1.key]!.protein * $1.grams / 100 } } }
    #expect(Double(protein.filter { $0 >= 100 }.count) / Double(protein.count) >= 0.7)
    // The weight still on its phases (4 kg lighter since 2026-11-29): 61 kg
    // for 155 days, down 130 kcal a day for 180 days (130 × 180 / 7700 ≈
    // 3 kg), then 30 days at maintenance.
    #expect(abs(year.days[154].kg - 61) < 0.5, "day 155: \(year.days[154].kg) kg")
    #expect(abs(year.days[334].kg - 58) < 0.5, "day 335: \(year.days[334].kg) kg")
    #expect(abs(year.days.last!.kg - 58) < 0.5, "today: \(year.days.last!.kg) kg")
    // Today: the breakfast as given (about 30 g protein, 50 g carbs, little
    // fat) and a morning gym session of 250 kcal.
    let today = try #require(year.days.last)
    let breakfast = try #require(today.meals.first { $0.name == DemoMenu.todayBreakfast.name })
    func total(_ f: (Per100) -> Double) -> Double { breakfast.items.reduce(0) { $0 + f(per100[$1.key]!) * $1.grams / 100 } }
    #expect((27...33).contains(total(\.protein)) && (45...55).contains(total(\.carbs)) && total(\.fat) < 8)
    #expect(today.gym != nil && today.gymKcal == 250 && today.gym!.start > breakfast.at)
    // Its 250 kcal count once the session is over (start + 90 min), not
    // before: half an hour into it, today has only the morning's hourly part.
    #expect(today.activeKcal >= 250, "today's active kcal \(today.activeKcal)")
    let during = Date(timeIntervalSince1970: (today.gym!.start + 30 * 60_000) / 1000)
    let early = DemoYear(
      .woman, today: FoodDay.foodDayKey(during), now: during, per100: per100, drinks: DemoLibrary.drinks.map(DemoLibrary.serving))
    #expect(early.days.last!.gym == nil && early.days.last!.activeKcal < 100, "\(early.days.last!.activeKcal) kcal mid-session")
    // Late that evening all of today's meals are in, none twice.
    let evening = Date(timeIntervalSince1970: now.timeIntervalSince1970 + 9.5 * 3600)
    let full = DemoYear(
      .woman, today: FoodDay.foodDayKey(evening), now: evening, per100: per100, drinks: DemoLibrary.drinks.map(DemoLibrary.serving))
    let todays = full.days.last!.meals.map(\.name)
    #expect(todays.count == 4 && Set(todays).count == 4, "today's meals: \(todays)")

    // Vegetarian: no meat in the library, by Fineli's own names.
    let meat = ["CHICKEN", "BEEF", "PORK", "HAM,", "HAM ", "TURKEY", "LAMB", "SAUSAGE", "BACON", "MEAT"]
    for f in DemoLibrary.foods {
      let name = try #require(try foodTables.food(.fineli, code: f.code)).nameEn.uppercased()
      #expect(!meat.contains { name.contains($0) }, "\(f.name) is Fineli \(f.code), \(name)")
    }

    let database = try demo()
    try database.writer.read { db in
      // Falling asleep: a median night under 15 min (24 until 2026-11-29),
      // the patterns' nights longer.
      let latency = try Double.fetchAll(db, sql: "SELECT latency_s / 60.0 FROM oura_daily WHERE latency_s IS NOT NULL ORDER BY 1")
      #expect(latency[latency.count / 2] < 15, "median \(latency[latency.count / 2]) min to fall asleep")
      // The three drinks were each had, and cigarettes logged.
      let drinks = try String.fetchSet(
        db,
        sql: """
          SELECT DISTINCT f.name FROM food_entry_items i JOIN foods f ON f.id = i.food_id WHERE f.substance = 'alcohol'
          """)
      #expect(drinks == ["Cider", "Gin long drink", "White wine"])
      let cigarettes = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM intake_entries WHERE unit = 'cigarette'") ?? 0
      #expect(cigarettes > 0)
      // Creatine: on the AM list, out of Insights.
      let creatine = try #require(try Row.fetchOne(db, sql: "SELECT id, in_insights FROM intake_products WHERE name = 'Creatine'"))
      #expect(creatine["in_insights"] as Bool == false)
      let id: String = creatine["id"]
      let onList = try Int.fetchOne(
        db, sql: "SELECT COUNT(*) FROM intake_routine_items WHERE routine = 'am' AND product_id = ?", arguments: [id]) ?? 0
      #expect(onList == 1)
    }
  }

  /// Her meals' timing and variety (problems found 2026-11-29): by the
  /// rules in DemoMeals, so none of the counts below is taken from a run.
  @Test func herMealsKeepTheirRules() throws {
    let per100 = try DemoLibrary.tableFoods(foodTables).mapValues(\.per100)
    let year = DemoYear(
      .woman, today: FoodDay.foodDayKey(now), now: now, per100: per100, drinks: DemoLibrary.drinks.map(DemoLibrary.serving))
    let days = year.days.dropLast()
    func minute(_ d: DemoDay, _ t: Double) -> Double { (t - epochMs(FoodDay.instant(d.day, 0, 0))) / 60_000 }
    // No meal from 45 min before a session to 15 min after its longest span.
    for d in days {
      guard let g = d.gym else { continue }
      let from = g.start - DemoYear.mealBeforeGymMinutes * 60_000
      let to = g.start + (DemoYear.gymMinutes + DemoYear.mealAfterGymMinutes) * 60_000
      let during = d.meals.filter { $0.at > from && $0.at < to }.map(\.name)
      #expect(during.isEmpty, "\(d.day): \(during) around the gym")
    }
    // A main two days running only as yesterday's dinner eaten for lunch,
    // so none runs more than two days.
    let mains = Set((DemoMenu.mains + DemoMenu.lowSeleniumMains).map(\.name))
    let dinnerNames = mains.union((DemoMenu.restaurant + [DemoMenu.fishMain, DemoMenu.christmasDinner]).map(\.name))
    for (a, b) in zip(year.days, year.days.dropFirst()) {
      let dinner = a.meals.last { dinnerNames.contains($0.name) }?.name
      let lunch = b.meals.first { mains.contains($0.name) }?.name
      let again = Set(a.meals.map(\.name)).intersection(b.meals.map(\.name)).intersection(mains)
      let leftover: Set<String> = lunch != nil && lunch == dinner ? [lunch!] : []
      #expect(again.isSubset(of: leftover), "\(b.day): \(again.subtracting(leftover)) again from yesterday")
    }
    // Her last week: never yesterday's breakfast.
    let breakfasts = Set(DemoMenu.lowSeleniumBreakfasts.map(\.name))
    let week = Array(days.suffix(7))
    for (a, b) in zip(week, week.dropFirst()) {
      let had = a.meals.first { breakfasts.contains($0.name) }?.name
      #expect(had == nil || had != b.meals.first { breakfasts.contains($0.name) }?.name, "\(b.day): yesterday's breakfast")
    }
    // A night out's dinner spread over 17:45–19:15 rather than 18:30 on
    // every one, and before the night starts.
    let outs = days.filter { $0.night != nil }
    let dinners = outs.map { d in minute(d, d.meals.last!.at) }
    #expect(outs.allSatisfy { $0.meals.last!.at < $0.night!.start }, "a night out's dinner after it starts")
    #expect((dinners.max()! - dinners.min()!) >= 60 && Set(dinners).count > outs.count / 2, "night-out dinners at \(dinners)")
  }

  /// Gym lists her templates in the plan's order, not by their random ids.
  @Test func templatesShowInTheirOrder() throws {
    let database = try demo()
    let names = try database.writer.read { try Readouts.templates($0).map(\.name) }
    #expect(names == DemoProfile.woman.templates.map(\.name))
  }

  /// No photos (2026-12-17): Show Progress photos is off, so Today has no
  /// photo day and Body no Progress photos row.
  @Test func showsNoProgressPhotos() throws {
    let database = try demo()
    let (shown, due) = try database.writer.read { db in
      (try Readouts.photoSettings(db).shown, try Readouts.photoDay(db, today: FoodDay.foodDayKey(now)))
    }
    #expect(shown == false)
    #expect(due == nil)
  }

  /// Micronutrient intake's 7 days (2026-11-29): selenium at about half,
  /// one more nutrient under its target, and only iodine short of data; her
  /// goal at maintenance, with no deficit.
  @Test func herLastWeek() throws {
    let database = try demo()
    try database.writer.read { db in
      guard case .ok(_, _, let gaps, _) = try Readouts.nutrientIntake(db, days: 7, now: now) else {
        Issue.record("no 7-day micronutrients"); return
      }
      let selenium = try #require(gaps.first { $0.key == "selenium" })
      #expect(selenium.status == .below && (35...60).contains(selenium.pct), "selenium at \(selenium.pct) %")
      #expect(gaps.filter { $0.status == .below && $0.key != "selenium" }.count >= 1)
      #expect(gaps.filter { $0.status == .unknown }.map(\.key) == ["iodine"])
      #expect(try Readouts.foodTargets(db).deficitKcal == 0)
    }
    // Sodium 2–3 g a day with her cooking salt, over the week and the month.
    // By hand: two mains a day at about 1.5 g salt each, 3 g × 387 mg/g
    // (Fineli 79) ≈ 1 160 mg, on top of the ~1 000 mg her unsalted foods gave.
    try database.writer.read { db in
      for days in [7, 30] {
        guard case .ok(_, _, let gaps, _) = try Readouts.nutrientIntake(db, days: days, now: now) else {
          Issue.record("no \(days)-day micronutrients"); continue
        }
        let sodium = try #require(gaps.first { $0.key == "sodium" })
        #expect((2000...3000).contains(sodium.avg), "\(days) days: \(sodium.avg) mg sodium a day")
      }
    }
  }
}
