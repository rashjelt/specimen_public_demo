// Step 5c: the night summary page and Recent nights, read from the local
// database (a night out ended by sleep, beers, a coffee, a pouch, Oura
// nights with a normal to compare against).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// 8.11.2026 12:00 Helsinki.
private let now = Timestamp.parse("2026-11-08T10:00:00Z")!

/// Also ExportTests' data.
func barNight() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    // 21 Oura nights; the night of 6.–7.11. (sleep at 23:10 Helsinki) has low HRV.
    let days = (0..<21).map { FoodDay.addDays("2026-11-08", -20 + $0) }
    let rows = days.enumerated().map { i, day in
      let hrv = day == "2026-11-07" ? 35 : 50 + (i % 3)
      return #"""
        {"user_id":"\#(user)","day":"\#(day)","hrv_avg":\#(hrv),"lowest_hr":\#(day == "2026-11-07" ? 58 : 50),"total_sleep_s":25000,
        "steps":\#(8000 + 100 * i),"latency_s":600,"efficiency":90,"deep_s":4200,"rem_s":5400,"readiness_score":80,
        "bedtime_start":"\#(FoodDay.addDays(day, -1))T21:00:00+00:00","bedtime_end":"\#(day)T05:00:00+00:00","raw":{},
        "synced_at":"\#(day)T06:00:00+00:00"}
        """#
    }
    try insert(db, "oura_daily", json: "[\(rows.joined(separator: ","))]")
    try insert(
      db, "nights",
      json: #"""
        [{"id":"n1","user_id":"\#(user)","day":"2026-11-06","started_at":"2026-11-06T16:00:00+00:00","ended_at":null,
          "resumed_at":null,"end_at":null,"end_source":null,"confirmed_at":null,"no_sleep":false,
          "created_at":"2026-11-06T16:00:00+00:00"}]
        """#)
    try insert(
      db, "food_entries",
      json: #"""
        [{"id":"b1","user_id":"\#(user)","day":"2026-11-06","name":"Beer","eaten_at":"2026-11-06T17:00:00+00:00",
          "created_at":"2026-11-06T17:00:00+00:00"},
         {"id":"b2","user_id":"\#(user)","day":"2026-11-06","name":"Beer","eaten_at":"2026-11-06T19:00:00+00:00",
          "created_at":"2026-11-06T19:00:00+00:00"},
         {"id":"m1","user_id":"\#(user)","day":"2026-11-06","name":"Dinner","eaten_at":"2026-11-06T15:00:00+00:00",
          "created_at":"2026-11-06T15:00:00+00:00"}]
        """#)
    try insert(
      db, "food_entry_items",
      json: #"""
        [{"id":"i1","user_id":"\#(user)","entry_id":"b1","position":0,"name":"Beer","grams":330,"kcal_100g":43,
          "protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,"unit":"ml","micros_100":{},"abv":4.7,"serving":330,"substance":"alcohol"},
         {"id":"i2","user_id":"\#(user)","entry_id":"b2","position":0,"name":"Beer","grams":330,"kcal_100g":43,
          "protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,"unit":"ml","micros_100":{},"abv":4.7,"serving":330,"substance":"alcohol"},
         {"id":"i3","user_id":"\#(user)","entry_id":"m1","position":0,"name":"Pasta","grams":300,"kcal_100g":150,
          "protein_100g":5,"carbs_100g":30,"fat_100g":2,"unit":"g","micros_100":{}}]
        """#)
    try insert(
      db, "intake_entries",
      json: #"""
        [{"id":"c1","user_id":"\#(user)","substance":"caffeine","name":"Coffee","unit":"cup","dose":1,
          "content":[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":80}],
          "taken_at":"2026-11-06T08:00:00+00:00","created_at":"2026-11-06T08:00:00+00:00"},
         {"id":"z1","user_id":"\#(user)","substance":"nicotine","name":"ZYN","unit":"pouch","dose":1,
          "content":[{"key":"nicotine","name":"Nicotine","unit":"mg","amount":6}],
          "taken_at":"2026-11-06T18:00:00+00:00","created_at":"2026-11-06T18:00:00+00:00"}]
        """#)
    try insert(
      db, "profile",
      json: #"""
        [{"user_id":"\#(user)","sex":"male","birth_date":"1990-05-01","height_cm":180,"show_micros_missing":false,
          "rest_after_last_set":false,"today_am":true,"today_am_until":840,"today_pm":true,"today_pm_from":1080,
          "show_caffeine":true,"show_nicotine":true,"show_night_out":true,"supplement_daily":false,"alcohol_on_substances":false,"show_rir":true,"show_supplements":true,"show_photos":true,"show_blood_pressure":false,"caffeine_free_level":"normal","caffeine_half_life_source":"nights"}]
        """#)
    try insert(
      db, "body_weights",
      json: #"[{"id":"w1","user_id":"\#(user)","measured_at":"2026-11-01T05:00:00+00:00","kg":80,"source":"manual","created_at":"2026-11-01T05:00:00+00:00"}]"#
    )
  }
  return database
}

@Suite struct NightSummaryReadoutTests {
  @Test func theNightOutWithItsSleepAndNormal() throws {
    let database = try barNight()
    let screen = try database.writer.read { try Readouts.night($0, day: "2026-11-06", now: now) }
    let s = try #require(screen.summary)
    #expect(screen.sexKnown)
    #expect(s.unit.nightsOut.map(\.row.id) == ["n1"])
    #expect(s.unit.sleep?.day == "2026-11-07")
    // Two beers (2 × 12.24 g) within 12 h before sleep, a pouch within 6 h: marked.
    #expect(s.mark?.nicotine == 1)
    let a = try #require(s.inputs.alcohol)
    #expect(a.drinks == 2)
    #expect(abs(a.grams - 2 * 330 * 4.7 * 0.789 / 100) < 1e-9)
    #expect(a.start == "2026-11-06T16:00:00.000Z")
    #expect(a.bac != nil)
    #expect(s.inputs.nicotine?.units == 1)
    #expect(s.inputs.caffeine?.mg == 80)
    let o = try #require(s.outcomes)
    #expect(o.baselineNights == 19)
    #expect(o.hrv.map { $0.diff < 0 } == true)
    #expect(o.lowestHr?.diff == 8)
    #expect(o.recovery == .back(1))
    #expect(s.nextDay?.day == "2026-11-07")
    #expect(s.nextDay?.complete == true)
    #expect(s.nextDay?.steps?.value == 9900)
    // The logged list: the coffee, both beers and the pouch (no dinner), oldest first.
    #expect(screen.rows.map(\.entryId) == ["c1", "b1", "z1", "b2"])
    #expect(screen.rows[1].detail == "330 ml, 12.2 g alcohol")
    #expect(screen.rows[2].detail == "1 pouch, 6 mg")
    // The pouch at 18:00 was during the night out (16:00 to sleep): listed
    // with it, so Today's card has no line (the drinks and the night out show it).
    #expect(NightReasons.line(s) == nil)
    #expect(NightReasons.names(s).marked == "alcohol (2 drinks)" && NightReasons.names(s).nightOut == "nicotine")
  }

  /// The page lists a supplement only with Affects sleep on (2026-11-25);
  /// the summary's own inputs (the export, the analyses) keep every dose.
  @Test func onlySupplementsThatAffectSleepAreListed() throws {
    let database = try barNight()
    try database.writer.write { db in
      try insert(
        db, "intake_products",
        json: #"""
          [{"id":"stim","user_id":"\#(user)","substance":"supplement","name":"Stimulant","unit":"dose","default_dose":1,
            "content":[],"strength":5,"strength_unit":"mg","archived":false,"position":0,
            "created_at":"2026-10-01T00:00:00+00:00","deleted_at":null},
           {"id":"crea","user_id":"\#(user)","substance":"supplement","name":"Creatine","unit":"dose","default_dose":1,
            "content":[],"strength":null,"strength_unit":null,"archived":false,"position":1,
            "created_at":"2026-10-01T00:00:00+00:00","deleted_at":null}]
          """#)
      try db.execute(sql: "UPDATE intake_products SET affects_sleep_hours = 9 WHERE id = 'stim'")
      // The log's name differs in case and spacing: the switch goes by supplementKey.
      try insert(
        db, "intake_entries",
        json: #"""
          [{"id":"s1","user_id":"\#(user)","substance":"supplement","name":" stimulant","unit":"dose","dose":1,"content":[],
            "strength":5,"strength_unit":"mg","taken_at":"2026-11-06T10:00:00+00:00","created_at":"2026-11-06T10:00:00+00:00"},
           {"id":"k1","user_id":"\#(user)","substance":"supplement","name":"Creatine","unit":"dose","dose":1,"content":[],
            "taken_at":"2026-11-06T11:00:00+00:00","created_at":"2026-11-06T11:00:00+00:00"}]
          """#)
    }
    let screen = try database.writer.read { try Readouts.night($0, day: "2026-11-06", now: now) }
    #expect(screen.summary?.inputs.items.map(\.key) == ["stimulant", "creatine"])
    #expect(screen.items.map(\.key) == ["stimulant"])
    #expect(screen.rows.map(\.entryId) == ["c1", "s1", "b1", "z1", "b2"])
  }

  @Test func theEditCardCountsTheRecordedNights() throws {
    let database = try barNight()
    // 21 Oura nights up to today, none with a late Melatonin.
    let n = try database.writer.read { try Readouts.lateNights($0, name: "Melatonin", now: now) }
    #expect(n == LateNights(late: 0, of: 21))
  }

  @Test func aNightWithoutDataHasNoSummary() throws {
    let database = try barNight()
    let screen = try database.writer.read { try Readouts.night($0, day: "2026-09-01", now: now) }
    #expect(screen.summary == nil && screen.rows.isEmpty)
  }

  @Test func recentNightsOnSubstances() throws {
    let database = try barNight()
    let home = try database.writer.read { try Readouts.substancesHome($0, now: now) }
    #expect(home.recent == [RecentNight(day: "2026-11-06", detail: "Night out, 2 drinks, nicotine 1")])
  }

  /// The row counts the whole night, as the summary does (2026-12-15). By
  /// hand: sleep onset 21:10 UTC (bedtime 21:00 + 600 s), so the mark's 12 h
  /// start at 09:10; a third beer at 08:30 is outside them (the mark keeps 2)
  /// but after the previous sleep's onset (5.11. 21:10), so the night has 3.
  @Test func recentNightsCountEveryDrinkOfTheNight() throws {
    let database = try barNight()
    try database.writer.write { db in
      try insert(
        db, "food_entries",
        json: #"""
          [{"id":"b0","user_id":"\#(user)","day":"2026-11-06","name":"Beer","eaten_at":"2026-11-06T08:30:00+00:00",
            "created_at":"2026-11-06T08:30:00+00:00"}]
          """#)
      try insert(
        db, "food_entry_items",
        json: #"""
          [{"id":"i0","user_id":"\#(user)","entry_id":"b0","position":0,"name":"Beer","grams":330,"kcal_100g":43,
            "protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,"unit":"ml","micros_100":{},"abv":4.7,"serving":330,"substance":"alcohol"}]
          """#)
    }
    let screen = try database.writer.read { try Readouts.night($0, day: "2026-11-06", now: now) }
    #expect(screen.summary?.mark?.drinks == 2 && screen.summary?.inputs.alcohol?.drinks == 3)
    let home = try database.writer.read { try Readouts.substancesHome($0, now: now) }
    #expect(home.recent == [RecentNight(day: "2026-11-06", detail: "Night out, 3 drinks, nicotine 1")])
  }

  /// Days marked not logged for substances (docs/skip-day-plan.md step 2):
  /// the night after is unknown; what was logged still shows.
  @Test func theNightAfterADayNotLoggedForSubstancesIsUnknown() throws {
    let database = try barNight()
    try database.setDayMarks(from: "2026-11-06", to: "2026-11-06", food: false, substances: true, now: now)
    let screen = try database.writer.read { try Readouts.night($0, day: "2026-11-06", now: now) }
    let s = try #require(screen.summary)
    #expect(s.substancesNotLogged && s.mark == nil && s.unit.sleep?.unknown == true)
    #expect(s.inputs.alcohol?.drinks == 2 && s.inputs.nicotine?.units == 1)
    #expect(screen.rows.map(\.entryId) == ["c1", "b1", "z1", "b2"])
    #expect(NightReasons.line(s) == nil)
    // The night out still shows on Substances with no late mark, listing what
    // was logged (2 beers of 330 ml, 1 pouch, a coffee), then step 4's words.
    let home = try database.writer.read { try Readouts.substancesHome($0, now: now) }
    #expect(home.recent == [RecentNight(day: "2026-11-06", detail: "Night out, 2 drinks, nicotine 1, caffeine. Substances weren't logged this day.")])
    // Insights leaves it out before anything is counted.
    let dose = try database.writer.read { try Readouts.doseData($0, now: now) }
    #expect(dose.unknownNights == ["2026-11-06"] && !dose.nights.contains { $0.day == "2026-11-06" })

    // Evening 4.11. marked too: the night that woke on 5.11. leaves the
    // 6.–7.11. night's normal (19 → 18); the edit card counts 21 − 2 = 19.
    try database.setDayMarks(from: "2026-11-04", to: "2026-11-04", food: false, substances: true, now: now)
    let again = try database.writer.read { try Readouts.night($0, day: "2026-11-06", now: now) }
    #expect(again.summary?.outcomes?.baselineNights == 18)
    let n = try database.writer.read { try Readouts.lateNights($0, name: "Melatonin", now: now) }
    #expect(n == LateNights(late: 0, of: 19))
  }

  /// Your height sets Widmark's r on the night summary, Substances and sleep
  /// and the export (audit sleep plan step B): a third beer at 20:40 UTC, 30
  /// min before sleep onset (21:10), the first two cleared by then. 80 kg,
  /// 180 cm, male: r 0.7186. Worked by hand in docs/decisions.md 2026-12-08
  /// "… step B" (without the height, r 0.68: 0.0750 ‰ and 0.0656 ‰ × h).
  @Test func yourHeightSetsTheBloodAlcohol() async throws {
    let database = try barNight()
    try await database.writer.write { db in
      try insert(
        db, "food_entries",
        json: #"""
          [{"id":"b3","user_id":"\#(user)","day":"2026-11-06","name":"Beer","eaten_at":"2026-11-06T20:40:00+00:00",
            "created_at":"2026-11-06T20:40:00+00:00"}]
          """#)
      try insert(
        db, "food_entry_items",
        json: #"""
          [{"id":"i4","user_id":"\#(user)","entry_id":"b3","position":0,"name":"Beer","grams":330,"kcal_100g":43,
            "protein_100g":0.5,"carbs_100g":3.6,"fat_100g":0,"unit":"ml","micros_100":{},"abv":4.7,"serving":330,"substance":"alcohol"}]
          """#)
    }
    let screen = try await database.writer.read { try Readouts.night($0, day: "2026-11-06", now: now) }
    let bac = try #require(screen.summary?.inputs.alcohol?.bac)
    #expect(abs(bac - 0.066914) < 1e-5)
    let dose = try await database.writer.read { try Readouts.doseData($0, now: now) }
    let loads = try #require(dose.nights.first { $0.day == "2026-11-06" }?.alcoholLoads)
    #expect(abs(loads[1] - 0.054491) < 1e-5)
    let doc = try await database.exportDoc(from: "2026-11-06", to: "2026-11-06", now: now)
    // The export's column, to 2 decimals: 0.05 (0.07 without the height).
    let json = try JSONSerialization.jsonObject(with: Data(Export.json(doc).utf8)) as? [String: Any]
    let day = try #require((json?["days"] as? [[String: Any]])?.first)
    let inputs = (day["night_after"] as? [String: Any])?["inputs"] as? [String: Any]
    #expect(inputs?["est_alcohol_during_sleep_permille_h"] as? Double == 0.05)
  }
}
