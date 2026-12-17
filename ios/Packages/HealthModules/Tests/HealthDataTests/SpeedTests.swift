// The speed audit (2026-11-12): times each part of a readout on a year of
// data. Run only on request: SPECIMEN_SPEED=1 swift test --filter SpeedTests
// (add -c release for the phone's optimised build; SPECIMEN_SPEED_DB=<path>
// times a copy of the phone's own database instead).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

@Suite(.enabled(if: ProcessInfo.processInfo.environment["SPECIMEN_SPEED"] != nil), .serialized)
struct SpeedTests {
  func database() throws -> (LocalDatabase, Date) {
    let env = ProcessInfo.processInfo.environment
    if let path = env["SPECIMEN_SPEED_DB"] {
      return (try LocalDatabase(userId: "speed", writer: try DatabaseQueue(path: path)), Date())
    }
    let database = try memoryDatabase()
    try SpeedSeed.fill(database)
    return (database, SpeedSeed.now)
  }

  /// Median of five runs, in ms.
  func time(_ label: String, _ db: Database, _ body: (Database) throws -> Void) rethrows -> Double {
    var runs: [Double] = []
    for _ in 0..<5 {
      let start = DispatchTime.now().uptimeNanoseconds
      try body(db)
      runs.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
    }
    let ms = runs.sorted()[2]
    print("speed \(label): \(String(format: "%.2f", ms)) ms")
    return ms
  }

  @Test func substancesHomeParts() throws {
    let (database, now) = try database()
    try database.writer.read { db in
      let since = isoString(ms: epochMs(now) - Readouts.substanceWindowMs)
      _ = try time("settings", db) { _ = try Readouts.substanceSettings($0) }
      _ = try time("nightsOut", db) { _ = try Readouts.nightsOut($0, now: now) }
      _ = try time("loggedEntries 36 h", db) { _ = try Readouts.loggedEntries($0, eatenSince: since) }
      _ = try time("foods (substance)", db) { _ = try Readouts.foodItems($0, where: "substance IS NOT NULL AND NOT archived") }
      _ = try time("intakeProducts", db) { _ = try Readouts.intakeProducts($0) }
      _ = try time("intakeEntries 36 h", db) { _ = try Readouts.intakeEntries($0, since: since) }
      _ = try time("routineData", db) { _ = try Readouts.routineData($0) }
      _ = try time("recentNights", db) { _ = try Readouts.recentNights($0, now: now) }
      _ = try time("lateLines", db) { _ = try Readouts.lateLines($0, now: now, foodDay: FoodDay.foodDayKey(now)) }
      _ = try time("substancesHome", db) { _ = try Readouts.substancesHome($0, now: now) }
    }
  }

  /// Train's readouts (2026-11-12), and the parts of the Train tab's.
  /// SPECIMEN_SPEED_SET_INDEXES=1 adds indexes on sets(session_id) and
  /// sets(exercise_id) first, to see whether the mirror needs them.
  @Test func trainParts() throws {
    let (database, now) = try database()
    if ProcessInfo.processInfo.environment["SPECIMEN_SPEED_SET_INDEXES"] != nil {
      try database.writer.write { db in
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS speed_sets_session ON sets (session_id)")
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS speed_sets_exercise ON sets (exercise_id)")
      }
    }
    try database.writer.read { db in
      let newest = try String.fetchOne(db, sql: "SELECT id FROM workout_sessions ORDER BY julianday(performed_at) DESC LIMIT 1")
      let busiest = try String.fetchOne(db, sql: "SELECT exercise_id FROM sets GROUP BY exercise_id ORDER BY COUNT(*) DESC LIMIT 1")
      _ = try time("templates", db) { _ = try Readouts.templates($0) }
      _ = try time("recentSessions", db) { _ = try Readouts.recentSessions($0) }
      let library = try Readouts.exercises(db)
      let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      _ = try time("otherExercises", db) { _ = try Readouts.yourExercises($0, library: library).others }
      _ = try time("monthSets", db) { _ = try Readouts.monthSets($0, foodToday: FoodDay.foodDayKey(now), known: byId) }
      _ = try time("deloadSets", db) { _ = try Readouts.deloadSets($0, from: Readouts.sinceIso(now, days: 13 * 7), to: nil) }
      let deload = try Readouts.deloadSets(db, from: Readouts.sinceIso(now, days: 13 * 7), to: nil)
      _ = time("Deload.hint", db) { _ in _ = Deload.hint(sets: deload, today: FoodDay.dayKey(now), hrv: nil) }
      let month = try Readouts.monthSets(db, foodToday: FoodDay.foodDayKey(now), known: byId)
      _ = time("Muscles.hardSets", db) { _ in _ = Muscles.hardSets(month, today: FoodDay.foodDayKey(now)) }
      _ = try time("hrv", db) { _ = try Readouts.hrv($0, fromDay: FoodDay.addDays(FoodDay.dayKey(now), -70), now: now) }
      _ = try time("exercises", db) { _ = try Readouts.exercises($0) }
      _ = try time("trainHome", db) { _ = try Readouts.trainHome($0, now: now) }
      if let newest {
        _ = try time("session", db) { _ = try Readouts.session($0, id: newest, now: now) }
        _ = try time("workoutPlan", db) { _ = try Readouts.workoutPlan($0, sessionId: newest) }
      }
      if let busiest { _ = try time("exerciseHistory", db) { _ = try Readouts.exerciseHistory($0, id: busiest, now: now) } }
    }
  }

  /// Late doses (2026-11-25): the exposures read over 490 days (Insights'
  /// year, its normals and the pattern's 60 nights), with caffeine in the
  /// seed's caffeine foods and logs and its supplements switched on, and
  /// DoseNights.build over a year of flagged nights.
  @Test func lateDoses() throws {
    let database = try memoryDatabase()
    try SpeedSeed.fill(database, days: 490)
    let now = SpeedSeed.now
    try database.writer.write { db in
      let caffeine = #"[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":80}]"#
      try db.execute(sql: "UPDATE food_entry_items SET micros_100 = ? WHERE substance = 'caffeine'", arguments: [caffeine])
      try db.execute(sql: "UPDATE intake_entries SET content = ? WHERE substance = 'caffeine'", arguments: [caffeine])
      try db.execute(sql: "UPDATE intake_products SET affects_sleep_hours = 9 WHERE substance IN ('supplement', 'nicotine')")
      try db.execute(sql: "UPDATE foods SET affects_sleep_hours = 2 WHERE substance = 'supplement'")
    }
    try database.writer.read { db in
      let today = FoodDay.dayKey(now)
      let since = Readouts.zonedIso(FoodDay.addDays(today, -490))
      _ = try time("exposures 490 days", db) { _ = try Readouts.exposures($0, since: since) }
      let exposures = try Readouts.exposures(db, since: since)
      print("speed exposures: \(exposures.count), caffeine \(exposures.filter { $0.caffeineMg > 0 }.count)")
      let fromDay = FoodDay.addDays(today, -(Dose.maxDays + NightOutcomes.baselineDays + 2))
      _ = try time("sleepNights 487 days, flagged", db) { _ = try Readouts.sleepNights($0, fromDay: fromDay, now: now) }
      let sleep = try Readouts.sleepNights(db, fromDay: fromDay, now: now)
      print("speed marked: \(sleep.oura.filter { $0.mark != nil }.count), pattern \(sleep.oura.filter { $0.mark?.pattern == true }.count)")
      _ = time("LateDoses.withPatterns", db) { _ in _ = LateDoses.withPatterns(sleep.oura) }
      let intake = try Readouts.intakeEntries(db, since: since).map(\.log)
      let foods = try Readouts.loggedEntries(db, fromDay: FoodDay.addDays(today, -490), toDay: today).compactMap { e in
        e.eatenAt == nil ? nil : e.foodLog
      }
      _ = time("DoseNights.build a year, flagged", db) { _ in
        _ = DoseNights.build(
          nights: sleep.nights, nightsOut: sleep.nightsOut, steps: [:], kcal: [:], foods: foods, intake: intake,
          since: FoodDay.addDays(today, -Dose.maxDays), today: today, foodToday: today)
      }
    }
  }

  /// Micronutrient intake (2026-11-26) on each period, with a profile (the
  /// seed has none, so `readouts` stops at "set your sex") and 25 micros on
  /// every logged item, as a label scan gives.
  @Test func nutrientIntakeParts() throws {
    let (database, now) = try database()
    if ProcessInfo.processInfo.environment["SPECIMEN_SPEED_DB"] == nil {
      try database.writer.write { db in
        try insert(
          db, "profile",
          json: #"""
            [{"user_id":"\#(SpeedSeed.user)","sex":"male","height_cm":180,"birth_date":"1990-05-01","accent_color":"#e11d48",
              "show_caffeine":true,"show_nicotine":true,"show_night_out":true,"supplement_daily":false,"alcohol_on_substances":false,"show_rir":true,"show_supplements":true,"show_photos":true,"show_blood_pressure":false,"caffeine_free_level":"normal","caffeine_half_life_source":"nights",
              "show_micros_missing":false,"rest_after_last_set":false,"today_am":true,"today_am_until":840,"today_pm":true,"today_pm_from":1080,
              "created_at":"2026-01-01T00:00:00+00:00"}]
            """#)
        let keys = Nnr.values(sex: .male, age: 36)!.map(\.key).filter { $0 != "fiber" }.prefix(25)
        for f in 0..<400 {
          let list = keys.enumerated().map { i, k in #"{"key":"\#(k)","name":"\#(k)","unit":"mg","amount":\#((f + i) % 17)}"# }
          try db.execute(
            sql: "UPDATE food_entry_items SET micros_100 = ? WHERE food_id = ?",
            arguments: ["[\(list.joined(separator: ","))]", "food-\(f)"])
        }
      }
    }
    try database.writer.read { db in
      let foodToday = FoodDay.foodDayKey(now)
      _ = try time("nightsOut", db) { _ = try Readouts.nightsOut($0, now: now) }
      for days in NutrientGaps.periods.map(\.days) {
        let first = FoodDay.addDays(foodToday, -days)
        _ = try time("loggedEntries \(days)", db) {
          _ = try Readouts.loggedEntries($0, fromDay: FoodDay.addDays(first, -1), toDay: foodToday)
        }
        _ = try time("intakeEntries \(days)", db) {
          _ = try Readouts.intakeEntries($0, since: Readouts.zonedIso(FoodDay.addDays(first, -2)))
        }
        _ = try time("nutrientIntake \(days)", db) { _ = try Readouts.nutrientIntake($0, days: days, now: now) }
      }
    }
  }

  /// Every daily screen's readout, whole.
  @Test func readouts() throws {
    let (database, now) = try database()
    let today = FoodDay.dayKey(now)
    try database.writer.read { db in
      _ = try time("todayHome", db) { _ = try Readouts.todayHome($0, now: now) }
      _ = try time("foodHome", db) { _ = try Readouts.foodHome($0, now: now) }
      _ = try time("trainHome", db) { _ = try Readouts.trainHome($0, now: now) }
      _ = try time("sessionEnergy (Recent sessions open)", db) { _ = try Readouts.sessionEnergy($0, now: now) }
      _ = try time("body", db) { _ = try Readouts.body($0) }
      _ = try time("substanceLibrary", db) { _ = try Readouts.substanceLibrary($0) }
      _ = try time("night", db) { _ = try Readouts.night($0, day: FoodDay.addDays(today, -3), now: now) }
      _ = try time("insightsHome", db) { _ = try Readouts.insightsHome($0, now: now) }
      _ = try time("suggestData", db) { _ = try Readouts.suggestData($0, today: today, now: now) }
      _ = try time("doseData", db) { _ = try Readouts.doseData($0, now: now) }
      _ = try time("nutrientIntake", db) { _ = try Readouts.nutrientIntake($0, days: 28, now: now) }
      _ = try time("settings", db) { _ = try Readouts.settings($0) }
    }
  }
}
