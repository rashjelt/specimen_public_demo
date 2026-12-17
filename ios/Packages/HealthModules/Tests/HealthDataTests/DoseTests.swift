// Step 7b: Insights → Substances and sleep from the local database: the
// first Substances log, supplement starts (one logged before the window),
// a night per sleep with what you had before it.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// Sun 8.11.2026 12:00 Helsinki.
private let now = Timestamp.parse("2026-11-08T10:00:00Z")!

private func doseDatabase() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    // 30 Oura nights, in bed 21:00Z (23:00 Helsinki) the evening before.
    let oura = (0..<30).map { i -> String in
      let d = FoodDay.addDays("2026-11-08", -29 + i)
      return #"""
        {"user_id":"\#(user)","day":"\#(d)","hrv_avg":\#(45 + i % 7),"lowest_hr":50,"total_sleep_s":27000,"sleep_score":80,
         "readiness_score":\#(78 + i % 5),"latency_s":600,"bedtime_start":"\#(FoodDay.addDays(d, -1))T21:00:00+00:00",
         "bedtime_end":"\#(d)T05:00:00+00:00","steps":\#(8000 + 100 * i),"active_kcal":500,"total_kcal":2400,
         "raw":{},"synced_at":"\#(d)T06:00:00+00:00"}
        """#
    }
    try insert(db, "oura_daily", json: "[\(oura.joined(separator: ","))]")

    // Coffee every morning from 25.10. (the first Substances log), magnesium every other evening.
    var intake: [String] = []
    for i in 0..<14 {
      let d = FoodDay.addDays("2026-10-25", i)
      intake.append(
        #"""
        {"id":"c\#(i)","user_id":"\#(user)","substance":"caffeine","name":"Coffee","unit":"cup","dose":1,
         "content":[{"key":"caffeine","name":"Caffeine","amount":100,"unit":"mg"}],"taken_at":"\#(d)T12:00:00+00:00",
         "created_at":"\#(d)T12:00:00+00:00"}
        """#)
      if i % 2 == 0 {
        intake.append(
          #"""
          {"id":"m\#(i)","user_id":"\#(user)","substance":"supplement","name":"Magnesium","unit":"dose","dose":1,"content":[],
           "strength":200,"strength_unit":"mg","taken_at":"\#(d)T18:00:00+00:00","created_at":"\#(d)T18:00:00+00:00"}
          """#)
      }
    }
    // Vitamin D logged before the window: known from its first day.
    intake.append(
      #"""
      {"id":"v0","user_id":"\#(user)","substance":"supplement","name":"Vitamin D","unit":"dose","dose":1,"content":[],
       "taken_at":"2025-01-10T07:00:00+00:00","created_at":"2025-01-10T07:00:00+00:00"}
      """#)
    intake.append(
      #"""
      {"id":"v1","user_id":"\#(user)","substance":"supplement","name":"vitamin d","unit":"dose","dose":1,"content":[],
       "taken_at":"2026-11-02T07:00:00+00:00","created_at":"2026-11-02T07:00:00+00:00"}
      """#)
    try insert(db, "intake_entries", json: "[\(intake.joined(separator: ","))]")

    // Two beers on 31.10.
    try insert(
      db, "food_entries",
      json: #"[{"id":"b1","user_id":"\#(user)","day":"2026-10-31","name":"Beer","eaten_at":"2026-10-31T17:00:00+00:00","created_at":"2026-10-31T17:00:00+00:00"}]"#
    )
    try insert(
      db, "food_entry_items",
      json: #"""
        [{"id":"b1i","user_id":"\#(user)","entry_id":"b1","position":0,"name":"Beer","grams":660,"kcal_100g":43,
          "protein_100g":0,"carbs_100g":3,"fat_100g":0,"unit":"ml","abv":5,"serving":330,"substance":"alcohol","micros_100":[]}]
        """#)
  }
  return database
}

@Suite struct DoseReadoutTests {
  @Test func nightsSinceTheFirstLog() throws {
    let database = try doseDatabase()
    let dose = try database.writer.read { try Readouts.doseData($0, now: now) }

    #expect(dose.firstLog == "2026-10-25T12:00:00+00:00" && dose.start == "2026-10-25")
    #expect(dose.supplements.map(\.name) == ["Magnesium", "vitamin d"])
    #expect(dose.supplements.map(\.since) == ["2026-10-25", FoodDay.addDays("2026-11-08", -487)])

    // Vitamin D starts the nights earlier than 12c: every sleep from 9.10. (the first night).
    #expect(dose.nights.first?.day == "2026-10-09" && dose.nights.last?.day == "2026-11-07")
    #expect(dose.substanceNights.first?.day == "2026-10-25" && dose.substanceNights.count == 14)

    let beer = try #require(dose.nights.first { $0.day == "2026-10-31" })
    #expect(abs(beer.alcoholG - 26.04) < 0.01 && beer.lengthMin == 0)
    #expect(beer.caffeineLeftMg > 0 && beer.caffeineDoses.count == 1)
    #expect(beer.took("magnesium") && !beer.took("vitamin d") && beer.bedtimeMin == -60)
    #expect(beer.outcomes[.hrv] != nil && beer.outcomes[.readiness] != nil)
    #expect(dose.nights.first { $0.day == "2026-11-01" }?.took("magnesium") == false)

    // The next day's steps once it's over, against your usual days (7 needed).
    #expect(beer.outcomes[.steps] != nil)
    if case .notYet(let n, let needed, _, let timing) = dose.halfLife {
      #expect(n == 14 && needed == 40 && !timing)
    } else {
      Issue.record("Expected notYet")
    }

    // Matched nights for alcohol: one night with it.
    let r = Dose.response(dose.substanceNights, .alcohol, .hrv)
    #expect(r.exposed == 1)
    if case .matched = r.kind {} else { Issue.record("Expected matched, got \(r.kind)") }
  }
}
