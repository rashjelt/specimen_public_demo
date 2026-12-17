// A day marked not logged on the phone (docs/skip-day-plan.md step 1): the
// hand-worked week through Food's readout and Export (docs/decisions.md
// "A day marked not logged: step 1"), Undo, a Fasted answer giving way,
// Today's question and the maintenance intake, and the refusals: nothing
// saved for a bad pick, none of a range's days when its save fails.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let user = "00000000-0000-0000-0000-000000000001"

private func home(_ database: LocalDatabase) throws -> FoodHome { try database.writer.read { try Readouts.foodHome($0, now: now) } }
private func marks(_ database: LocalDatabase) throws -> [String] {
  try database.writer.read { try String.fetchAll($0, sql: "SELECT day FROM local_day_marks ORDER BY day") }
}

/// Mon–Thu 2–5 Nov: 2 100, 1 900 and 2 000 kcal, then an 800 kcal breakfast.
private func week() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    try insert(
      db, "foods",
      json: """
        [{"id":"kcal","user_id":"\(user)","name":"Food","kcal_100g":100,"protein_100g":0,"carbs_100g":0,"fat_100g":0,
          "fiber_100g":null,"default_grams":100,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
          "micros":[],"substance":null,"abv":null,"serving":null,"kcal_auto":false}]
        """)
  }
  for (day, kcal, name) in [
    ("2026-11-02", 2100.0, "Lunch"), ("2026-11-03", 1900.0, "Lunch"), ("2026-11-04", 2000.0, "Lunch"),
    ("2026-11-05", 800.0, "Breakfast"),
  ] {
    _ = try database.logEntry(day: day, name: name, mealId: nil, items: [MealItemInput(foodId: "kcal", grams: kcal)], now: now)
  }
  return database
}

@Suite struct DayMarkDataTests {
  @Test func theHandWorkedWeekAndUndo() async throws {
    let database = try week()
    try database.setDayMarks(from: "2026-11-05", to: "2026-11-05", food: true, substances: false, now: now)
    var food = try home(database)
    var r = Nutrition.summarizeWeek(food.days, "2026-11-05", goal: { _ in nil }).range
    #expect(r.daysLogged == 3 && r.avgKcal == 2000)
    // Its breakfast stays saved and shown, as entered.
    #expect(food.entries.count == 4 && food.days["2026-11-05"]?.totals.kcal == 800)
    #expect(food.foodMarked == ["2026-11-05"] && food.dayMarks == [DayMarkRow(day: "2026-11-05", food: true, substances: false)])
    // The learned maintenance reads no intake for it.
    #expect(food.goal.intakeByDay["2026-11-05"] == nil && food.goal.intakeByDay["2026-11-04"] == 2000)
    var doc = try await database.exportDoc(from: "2026-11-02", to: "2026-11-08", now: now)
    #expect(doc.daysLogged == 3 && doc.avgKcal == 2000)
    #expect(doc.json.pretty.contains("\"food_not_logged\": true") && doc.json.pretty.contains("\"day_marks\""))

    try database.clearDayMark(day: "2026-11-05")
    food = try home(database)
    r = Nutrition.summarizeWeek(food.days, "2026-11-05", goal: { _ in nil }).range
    #expect(r.daysLogged == 4 && r.avgKcal == 1700)
    #expect(food.goal.intakeByDay["2026-11-05"] == 800)
    doc = try await database.exportDoc(from: "2026-11-02", to: "2026-11-08", now: now)
    #expect(doc.daysLogged == 4 && doc.avgKcal == 1700 && !doc.json.pretty.contains("\"day_marks\""))
  }

  @Test func aFoodMarkRemovesAFastedAnswerAndTodaysQuestion() throws {
    let database = try week()
    // Yesterday (6 Nov) has nothing logged: Today asks.
    func question() throws -> Double? { try database.writer.read { try Readouts.todayHome($0, now: now) }.fastingKcal }
    #expect(try question() == 0)
    try database.setFoodDayMark(day: "2026-11-06", status: .fasted, now: now)
    try database.setFoodDayMark(day: "2026-11-01", status: .fasted, now: now)
    // A substances-only mark leaves the Fasted answer.
    try database.setDayMarks(from: "2026-11-06", to: "2026-11-06", food: false, substances: true, now: now)
    #expect(try home(database).marks.count == 2)
    try database.setDayMarks(from: "2026-11-06", to: "2026-11-06", food: true, substances: true, now: now)
    let food = try home(database)
    #expect(food.marks.map(\.day) == ["2026-11-01"])
    #expect(food.dayMarks == [DayMarkRow(day: "2026-11-06", food: true, substances: true)])
    try database.clearDayMark(day: "2026-11-06")
    #expect(try question() == 0)
    try database.setDayMarks(from: "2026-11-06", to: "2026-11-06", food: true, substances: false, now: now)
    #expect(try question() == nil)
  }

  @Test func aBadPickIsRefusedWithNothingSaved() throws {
    let database = try week()
    try database.setDayMarks(from: "2026-11-03", to: "2026-11-03", food: true, substances: false, now: now)
    let before = try marks(database)
    // Today on the calendar is 7 Nov: 7 Dec is 30 days ahead, 8 Dec 31.
    for (from, to, food, substances) in [
      ("2026-11-04", "2026-11-04", false, false), ("2026-11-4", "2026-11-04", true, false),
      ("2026-02-30", "2026-03-01", true, false), ("2026-12-08", "2026-12-08", true, true),
      ("2026-12-01", "2026-12-08", false, true), ("2026-11-05", "2026-11-04", true, false),
    ] {
      #expect(throws: InputError.self) { try database.setDayMarks(from: from, to: to, food: food, substances: substances, now: now) }
    }
    #expect(throws: InputError.self) { try database.clearDayMark(day: "5.11.2026") }
    #expect(try marks(database) == before)
    try database.setDayMarks(from: "2026-12-07", to: "2026-12-07", food: true, substances: false, now: now)
    #expect(try marks(database) == ["2026-11-03", "2026-12-07"])
    // The table refuses a row with neither flag on its own too.
    #expect(throws: (any Error).self) {
      try database.writer.write {
        try $0.execute(sql: "INSERT INTO local_day_marks VALUES ('2026-11-09', 0, 0, 'x', 'x')")
      }
    }
  }

  @Test func aRangeThatFailsWritesNoneOfItsDays() throws {
    let database = try week()
    try database.setFoodDayMark(day: "2026-11-02", status: .fasted, now: now)
    // The save fails on its third day.
    try database.writer.write {
      try $0.execute(
        sql: """
          CREATE TRIGGER fail_third BEFORE INSERT ON local_day_marks WHEN NEW.day = '2026-11-04'
          BEGIN SELECT RAISE(ABORT, 'disk full'); END
          """)
    }
    #expect(throws: (any Error).self) {
      try database.setDayMarks(from: "2026-11-02", to: "2026-11-06", food: true, substances: true, now: now)
    }
    #expect(try marks(database).isEmpty)
    #expect(try home(database).marks.map(\.day) == ["2026-11-02"])
  }

  @Test func aRangeMarksEachDayAndReplacesItsFlags() throws {
    let database = try week()
    try database.setDayMarks(from: "2026-11-03", to: "2026-11-05", food: true, substances: false, now: now)
    try database.setDayMarks(from: "2026-11-05", to: "2026-11-06", food: false, substances: true, now: now)
    #expect(
      try database.dayMarks() == [
        DayMarkRow(day: "2026-11-03", food: true, substances: false), DayMarkRow(day: "2026-11-04", food: true, substances: false),
        DayMarkRow(day: "2026-11-05", food: false, substances: true), DayMarkRow(day: "2026-11-06", food: false, substances: true),
      ])
    // Day 5 is only substances now: its breakfast counts again.
    let r = Nutrition.summarizeWeek(try home(database).days, "2026-11-05", goal: { _ in nil }).range
    #expect(r.daysLogged == 2 && r.avgKcal == 1450)
  }

  /// Step 3: "Count the day again" and a tab's Undo take off only their
  /// flags; the hand-worked week counts day 5 again (4 days, 1 700 kcal).
  @Test func countingTheDayAgainTakesOffOnlyItsFlags() throws {
    let database = try week()
    try database.setDayMarks(from: "2026-11-05", to: "2026-11-05", food: true, substances: true, now: now)
    try database.countDayAgain(day: "2026-11-05", LogKinds(food: true, substances: false), now: now)
    #expect(try database.dayMarks() == [DayMarkRow(day: "2026-11-05", food: false, substances: true)])
    let r = Nutrition.summarizeWeek(try home(database).days, "2026-11-05", goal: { _ in nil }).range
    #expect(r.daysLogged == 4 && r.avgKcal == 1700)
    // An unmarked day, or a flag that isn't on, changes nothing.
    try database.countDayAgain(day: "2026-11-04", .intake, now: now)
    #expect(try database.dayMarks().count == 1)
    try database.countDayAgain(day: "2026-11-05", .intake, now: now)
    #expect(try database.dayMarks().isEmpty)
    #expect(throws: InputError.self) { try database.countDayAgain(day: "5.11.2026", .intake, now: now) }
  }

  /// The sheet's earliest day is the first log, food or intake.
  @Test func theFirstLogIsTheEarliestOfFoodAndIntake() throws {
    let database = try week()
    func state() throws -> DayMarkState { try database.writer.read { try Readouts.dayMarkState($0) } }
    #expect(try state().firstLog == "2026-11-02")
    try database.writer.write {
      try $0.execute(
        sql: """
          INSERT INTO intake_entries (id, user_id, substance, product_id, name, unit, dose, content, strength, strength_unit,
            taken_at, created_at, routine, updated_at, change_xid)
          VALUES ('n1', '\(user)', 'nicotine', NULL, 'Pouch', 'pouch', 1, '[]', NULL, NULL,
            '2026-10-30T22:30:00.000Z', '2026-10-30T22:30:00.000Z', NULL, '2026-10-30T22:30:00.000Z', 1)
          """)
    }
    // 22:30 UTC on 30 Oct is 00:30 on 31 Oct in Helsinki.
    #expect(try state().firstLog == "2026-10-31")
  }
}
