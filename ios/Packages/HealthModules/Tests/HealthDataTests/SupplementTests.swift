// Step 5b: supplements' lists, schedules and skips, and the circles from
// the logs.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// 2026-11-07 10:00 in Helsinki (08:00Z).
private let morning = Date(timeIntervalSince1970: 1_794_038_400)

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func write<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T { try database.writer.write(update) }
private func home(_ database: LocalDatabase) throws -> SubstancesHome {
  try read(database) { try Readouts.substancesHome($0, now: morning) }
}

/// Vitamin D on AM, magnesium on nothing, fish oil (a food).
func cabinet() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try write(database) { db in
    try insert(
      db, "intake_products",
      json: """
        [{"id":"vitd","user_id":"\(user)","substance":"supplement","name":"Vitamin D","unit":"dose","default_dose":1,
          "content":[{"key":"vitamin_d","name":"Vitamin D","unit":"µg","amount":25}],"strength":25,"strength_unit":"µg",
          "archived":false,"position":0,"created_at":"2026-10-01T00:00:00+00:00","deleted_at":null},
         {"id":"mg","user_id":"\(user)","substance":"supplement","name":"Magnesium","unit":"dose","default_dose":1,
          "content":[],"strength":null,"strength_unit":null,
          "archived":false,"position":1,"created_at":"2026-10-01T00:00:00+00:00","deleted_at":null}]
        """)
    try insert(
      db, "foods",
      json: """
        [{"id":"fish","user_id":"\(user)","name":"Fish oil","kcal_100g":900,"protein_100g":0,"carbs_100g":0,"fat_100g":100,
          "fiber_100g":null,"default_grams":1,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
          "micros":[],"substance":"supplement","abv":null,"serving":1,"kcal_auto":false}]
        """)
    try insert(
      db, "intake_routine_items",
      json: """
        [{"id":"am1","user_id":"\(user)","routine":"am","product_id":"vitd","food_id":null,"position":0,
          "created_at":"2026-10-01T00:00:00+00:00"}]
        """)
  }
  return database
}

@Suite struct SupplementTests {
  @Test func supplementsAndTheirLines() throws {
    let h = try home(try cabinet())
    #expect(h.supplements.map(\.name) == ["Fish oil", "Magnesium", "Vitamin D"])
    #expect(h.supplements.map(\.sub) == ["9 kcal per dose", "No strength set", "25 µg"])
    #expect(h.lists.map(\.id) == ["am1"])
    #expect(Routine.asNeeded(h.supplements.map(\.ref), h.lists).map(\.key) == ["fish", "mg"])
  }

  @Test func aTickFillsTheCircleAndAsNeededCounts() throws {
    let database = try cabinet()
    var h = try home(database)
    let vitd = try #require(h.products.first { $0.id == "vitd" })
    let id = try database.logIntake(product: vitd, at: "2026-11-07T07:30:00.000Z", routine: "am", now: morning)
    let fish = try #require(h.foods.first { $0.id == "fish" })
    _ = try database.logExact(food: fish, at: "2026-11-07T07:40:00.000Z", day: "2026-11-07", dose: 2, now: morning)
    h = try home(database)
    let logs = h.routineLogs(now: morning)
    let ticks = Routine.ticks(h.lists, logs, day: "2026-11-07")
    #expect(ticks["am1"]?.id == id)
    #expect(Routine.asNeededCount(logs, .food("fish"), day: "2026-11-07") == 2)
  }

  @Test func placingSavesEachChangedListWhole() throws {
    let database = try cabinet()
    try database.placeSupplement(.product("vitd"), .both, now: morning)
    try database.placeSupplement(.product("mg"), .pm, now: morning)
    let h = try home(database)
    #expect(Routine.listOf(h.lists, "pm").map(\.ref.key) == ["vitd", "mg"])
    #expect(Routine.placementOf(h.lists, .product("vitd")) == .both)
    // Off every list: As needed again.
    try database.placeSupplement(.product("vitd"), .asNeeded, now: morning)
    #expect(Routine.placementOf(try home(database).lists, .product("vitd")) == .asNeeded)
  }

  @Test func aScheduleReplacesTheOldOne() throws {
    let database = try cabinet()
    try database.setRoutineSchedule(.product("vitd"), everyDays: 3.54, startDay: "2026-11-07", now: morning)
    try database.setRoutineSchedule(.product("vitd"), everyDays: 2, startDay: "2026-11-07", now: morning)
    #expect(try home(database).routine.schedules.map(\.everyDays) == [2])
    // Daily: no row.
    try database.setRoutineSchedule(.product("vitd"), everyDays: nil, startDay: "2026-11-07", now: morning)
    #expect(try home(database).routine.schedules.isEmpty)
    #expect(throws: InputError.self) {
      try database.setRoutineSchedule(.product("vitd"), everyDays: 61, startDay: "2026-11-07", now: morning)
    }
  }

  // Typed values saved as typed (docs/audit-save-failures-plan.md step 3):
  // Every 3.25 days is kept (it used to become 3.3, due on 24.11. in place
  // of 23.11.; the days by hand in docs/decisions.md 2026-12-08 "The
  // audit's save failures, step 3"), 1.46 refused.
  @Test func everyXDaysIsSavedAsTypedAndCheckedAsTyped() throws {
    let database = try cabinet()
    try database.setRoutineSchedule(.product("vitd"), everyDays: 3.25, startDay: "2026-11-01", now: morning)
    let schedule = try #require(try home(database).routine.schedules.first)
    #expect(schedule.everyDays == 3.25)
    let due = (0..<28).map { FoodDay.addDays("2026-11-01", $0) }.filter { Routine.isDue(schedule, day: $0) }
    #expect(
      due == [
        "2026-11-01", "2026-11-04", "2026-11-07", "2026-11-10", "2026-11-14", "2026-11-17", "2026-11-20", "2026-11-23",
        "2026-11-27",
      ])
    #expect(throws: InputError.self) {
      try database.setRoutineSchedule(.product("vitd"), everyDays: 1.46, startDay: "2026-11-01", now: morning)
    }
    #expect(try home(database).routine.schedules.map(\.everyDays) == [3.25])
  }

  @Test func skipAndUndo() throws {
    let database = try cabinet()
    try database.skipRoutine(.product("vitd"), routine: "am", day: "2026-11-07", now: morning)
    // A second skip of the same is ignored (the unique key).
    try database.skipRoutine(.product("vitd"), routine: "am", day: "2026-11-07", now: morning)
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM intake_routine_skips") } == 1)
    let h = try home(database)
    let t = Routine.listToday(
      Routine.listOf(h.lists, "am"), ticks: [:], skips: h.routine.skips, schedules: h.routine.schedules, day: "2026-11-07")
    #expect(t.skipped.map(\.id) == ["am1"] && t.open.isEmpty)
    try database.unskipRoutine(.product("vitd"), routine: "am", day: "2026-11-07", now: morning)
    #expect(try home(database).routine.skips.isEmpty)
  }

  // Late doses plan step 5, the plan's hand values: asleep 23:30, 9 h, an
  // 8 h half-life: from 14:30; with yesterday's 08:00 dose from 13:38; a
  // dose at 15:00 makes tonight late (the line keeps its words, 2026-12-15).
  @Test func asNeededCarriesTheStatusLineOfASwitchedItemOnly() throws {
    let database = try cabinet()
    try database.setSupplementSwitches(
      kind: "product", id: "mg", affectsSleepHours: 9, halfLifeHours: 8, positive: false, inInsights: true, now: morning)
    func line(_ id: String, now: Date = morning) throws -> String? {
      let h = try read(database) { try Readouts.substancesHome($0, now: now) }
      return h.lateLine(try #require(h.supplements.first { $0.id == id }))
    }
    // No nights yet: no usual bedtime, no line.
    #expect(try line("mg") == nil)
    try write(database) { db in
      // 14 nights asleep at 23:30 Helsinki (summer time ends within them).
      let rows = (0..<14).map { i in
        let day = FoodDay.addDays("2026-11-07", -i)
        let bed = isoString(ms: FoodDay.zonedToUtcMs(FoodDay.addDays(day, -1), 23, 30))
        return #"""
          {"user_id":"\#(user)","day":"\#(day)","total_sleep_s":25000,"bedtime_start":"\#(bed)",
          "bedtime_end":"\#(day)T05:00:00+00:00","raw":{},"synced_at":"\#(day)T06:00:00+00:00"}
          """#
      }
      try insert(db, "oura_daily", json: "[\(rows.joined(separator: ","))]")
    }
    #expect(try line("mg") == "late from 14:30")
    #expect(try line("vitd") == nil)
    let mg = try #require(try home(database).products.first { $0.id == "mg" })
    // Yesterday 08:00 Helsinki: from 13:38, shown as 13:30.
    try database.logIntake(product: mg, at: "2026-11-06T06:00:00.000Z", now: morning)
    #expect(try line("mg") == "late from 13:30")
    // Today 15:00 Helsinki, read at 16:00.
    let afternoon = morning.addingTimeInterval(6 * 3600)
    try database.logIntake(product: mg, at: "2026-11-07T13:00:00.000Z", now: afternoon)
    // Tonight is late now; the words stay, at 23:30 − 9 h.
    #expect(try line("mg", now: afternoon) == "late from 14:30")
  }

  // Batch E5: a skip whose item was purged keeps only its name.
  @Test func aSkipWithoutItsItemIsOnNoList() throws {
    let database = try cabinet()
    try write(database) { db in
      try insert(
        db, "intake_routine_skips",
        json: """
          [{"id":"k1","user_id":"\(user)","routine":"am","product_id":null,"food_id":null,"name":"Zinc","day":"2026-11-07",
            "created_at":"2026-11-07T06:00:00+00:00"},
           {"id":"k2","user_id":"\(user)","routine":"am","product_id":"vitd","food_id":null,"name":null,"day":"2026-11-07",
            "created_at":"2026-11-07T06:00:00+00:00"}]
          """)
    }
    #expect(try home(database).routine.skips.map(\.id) == ["k2"])
  }
}
