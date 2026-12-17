// The speed audit's before/after check (2026-11-12): every readout's
// output on a year of made-up data, written as text so two builds can be
// compared with diff. Run only on request:
// SPECIMEN_GOLDEN_OUT=<file> swift test --filter SpeedGolden
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

@Suite(.enabled(if: ProcessInfo.processInfo.environment["SPECIMEN_GOLDEN_OUT"] != nil))
struct SpeedGolden {
  @Test func writesEveryReadout() throws {
    let database = try memoryDatabase()
    try SpeedSeed.fill(database)
    let now = SpeedSeed.now
    let today = FoodDay.dayKey(now)
    var out: [String] = []
    func add(_ label: String, _ value: Any) { out.append("== \(label)\n\(String(reflecting: value))") }
    try database.writer.read { db in
      add("substancesHome", try Readouts.substancesHome(db, now: now))
      add("substanceLibrary", try Readouts.substanceLibrary(db))
      add("nightsOut", try Readouts.nightsOut(db, now: now))
      add("recentNights", try Readouts.recentNights(db, now: now))
      let sleep = try Readouts.sleepNights(db, fromDay: FoodDay.addDays(today, -400), now: now)
      add("sleepNights", (sleep.oura, sleep.nightsOut, sleep.nights))
      for back in [3, 10, 100] { add("night -\(back)", try Readouts.night(db, day: FoodDay.addDays(today, -back), now: now)) }
      add("todayHome", try Readouts.todayHome(db, now: now))
      add("foodHome", try Readouts.foodHome(db, now: now))
      add("insightsHome", try Readouts.insightsHome(db, now: now))
      add("doseData", try Readouts.doseData(db, now: now))
      add("nutrientIntake", try Readouts.nutrientIntake(db, days: 28, now: now))
      add("suggestData", try Readouts.suggestData(db, today: today, now: now))
      add("food", try Readouts.food(db, now: now))
      add("substances", try Readouts.substances(db, now: now))
      add("body", try Readouts.body(db))
      add("exportDoc", try Readouts.exportDoc(db, from: FoodDay.addDays(today, -30), to: today, now: now))
      add("trainHome", try Readouts.trainHome(db, now: now))
      for id in try String.fetchAll(db, sql: "SELECT id FROM workout_sessions ORDER BY julianday(performed_at) DESC LIMIT 3") {
        add("session \(id)", try Readouts.session(db, id: id, now: now))
        add("workoutPlan \(id)", try Readouts.workoutPlan(db, sessionId: id))
      }
      for id in ["ex-0", "ex-7", "ex-45", "ex-59"] { add("exerciseHistory \(id)", try Readouts.exerciseHistory(db, id: id, now: now)) }
    }
    try out.joined(separator: "\n").write(
      toFile: ProcessInfo.processInfo.environment["SPECIMEN_GOLDEN_OUT"]!, atomically: true, encoding: .utf8)
  }
}
