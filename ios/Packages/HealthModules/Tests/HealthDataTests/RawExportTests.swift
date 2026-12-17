// Food → Export → Raw data (JSON): the logged rows as stored (NightTests'
// bar night plus a gym session, a tea, a skip, a fasted day and a day marked
// not logged for substances): nested
// items and sets with the exercise's name, values and timestamps unrounded,
// the range kept, a meal just logged in, a column added later shown.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let now = Timestamp.parse("2026-11-08T10:00:00Z")!

private func gymWeek() throws -> LocalDatabase {
  let database = try barNight()
  try database.writer.write { db in
    try insert(
      db, "exercises",
      json: #"""
        [{"id":"x1","user_id":"\#(user)","name":"Bench press","muscle_group":"chest","equipment":"barbell","is_dumbbell":false,
          "increment_kg":2.5,"created_at":"2026-10-01T00:00:00+00:00","rest_seconds":120}]
        """#)
    try insert(
      db, "workout_sessions",
      json: #"""
        [{"id":"g1","user_id":"\#(user)","performed_at":"2026-11-05T16:00:00+00:00","created_at":"2026-11-05T16:00:00+00:00"}]
        """#)
    try insert(
      db, "sets",
      json: #"""
        [{"id":"s2","user_id":"\#(user)","session_id":"g1","exercise_id":"x1","position":1,"reps":7,"weight_kg":62.5,
          "is_warmup":false,"rir":2,"created_at":"2026-11-05T16:10:00+00:00","done_at":"2026-11-05T16:10:00.123456+00:00"},
         {"id":"s1","user_id":"\#(user)","session_id":"g1","exercise_id":"x1","position":0,"reps":10,"weight_kg":40,
          "is_warmup":true,"rir":null,"created_at":"2026-11-05T16:05:00+00:00"}]
        """#)
    try insert(
      db, "intake_entries",
      json: #"""
        [{"id":"t1","user_id":"\#(user)","substance":"caffeine","name":"Tea","unit":"cup","dose":1.25,
          "content":[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":47.5}],
          "taken_at":"2026-11-05T10:00:00.123456+00:00","created_at":"2026-11-05T10:00:01+00:00"},
         {"id":"late","user_id":"\#(user)","substance":"caffeine","name":"Espresso","unit":"shot","dose":1,
          "content":[],"taken_at":"2026-11-07T10:00:00+00:00","created_at":"2026-11-07T10:00:00+00:00"}]
        """#)
    try insert(
      db, "intake_routine_skips",
      json: #"[{"id":"k1","user_id":"\#(user)","routine":"am","day":"2026-11-05","created_at":"2026-11-05T06:00:00+00:00"}]"#)
    try insert(db, "food_day_marks", json: #"[{"user_id":"\#(user)","day":"2026-11-04","status":"fasted"}]"#)
    try insert(
      db, "body_weights",
      json: #"[{"id":"w0","user_id":"\#(user)","measured_at":"2026-10-30T05:00:00+00:00","kg":81.35,"source":"manual","created_at":"2026-10-30T05:00:00+00:00"}]"#
    )
    try insert(
      db, "blood_pressure_readings",
      json: #"[{"id":"b1","user_id":"\#(user)","measured_at":"2026-11-05T05:40:00+00:00","systolic":128,"diastolic":82,"pulse":null,"note":"fasted","source":"manual","created_at":"2026-11-05T05:41:00+00:00"}]"#
    )
  }
  try database.setDayMarks(from: "2026-11-03", to: "2026-11-03", food: false, substances: true, now: now)
  return database
}

private func object(_ text: String) throws -> [String: Any] {
  try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
}

@Suite struct RawExportTests {
  @Test func everyLoggedRowAsStored() async throws {
    let database = try gymWeek()
    let text = try await database.rawExport(from: "2026-11-01", to: "2026-11-06", now: now)
    let json = try object(text)
    #expect(json["generated_at"] as? String == "2026-11-08T10:00:00.000Z" && json["time_zone"] as? String == "Europe/Helsinki")
    #expect(
      Array(json.keys).sorted() == [
        "blood_pressure_readings", "body_weights", "food_day_marks", "food_entries", "generated_at", "intake_entries", "intake_routine_skips",
        "local_day_marks", "nights", "range", "time_zone", "workout_sessions",
      ])

    // Meals in time order, each with its items; no owner, sync counter or parent id.
    let meals = try #require(json["food_entries"] as? [[String: Any]])
    #expect(meals.map { $0["name"] as? String } == ["Dinner", "Beer", "Beer"])
    #expect(meals[0]["user_id"] == nil && meals[0]["change_xid"] == nil && meals[0]["updated_at"] != nil)
    let beer = try #require((meals[1]["items"] as? [[String: Any]])?.first)
    #expect(beer["abv"] as? Double == 4.7 && beer["protein_100g"] as? Double == 0.5 && beer["entry_id"] == nil)
    #expect(beer["micros_100"] is [String: Any])

    // Each caffeine log on its own, unrounded, its time exactly as saved; the 7th is outside the range.
    let intake = try #require(json["intake_entries"] as? [[String: Any]])
    #expect(intake.map { $0["name"] as? String } == ["Tea", "Coffee", "ZYN"])
    #expect(intake[0]["taken_at"] as? String == "2026-11-05T10:00:00.123456+00:00" && intake[0]["dose"] as? Double == 1.25)
    #expect(((intake[0]["content"] as? [[String: Any]])?.first?["amount"] as? Double) == 47.5)

    // The session with its sets in order, the exercise's name, booleans as booleans.
    let sessions = try #require(json["workout_sessions"] as? [[String: Any]])
    let sets = try #require(sessions.first?["sets"] as? [[String: Any]])
    #expect(sets.map { $0["id"] as? String } == ["s1", "s2"])
    #expect(sets[1]["exercise"] as? String == "Bench press" && sets[1]["weight_kg"] as? Double == 62.5)
    #expect(sets[0]["is_warmup"] as? Bool == true && sets[0]["rir"] is NSNull && sets[0]["session_id"] == nil)

    #expect((json["body_weights"] as? [[String: Any]])?.map { $0["id"] as? String } == ["w1"])
    let bp = try #require((json["blood_pressure_readings"] as? [[String: Any]])?.first)
    #expect(bp["systolic"] as? Double == 128 && bp["note"] as? String == "fasted" && bp["pulse"] is NSNull)
    #expect((json["intake_routine_skips"] as? [[String: Any]])?.first?["routine"] as? String == "am")
    #expect((json["food_day_marks"] as? [[String: Any]])?.first?["status"] as? String == "fasted")
    let mark = try #require((json["local_day_marks"] as? [[String: Any]])?.first)
    #expect(mark["day"] as? String == "2026-11-03" && mark["food"] as? Bool == false && mark["substances"] as? Bool == true)
    #expect((json["nights"] as? [[String: Any]])?.first?["no_sleep"] as? Bool == false)
    #expect(text.contains("\"kg\": 80,") && text.contains("\"weight_kg\": 62.5,"))
  }

  @Test func aMealJustLoggedIsIn() async throws {
    let database = try gymWeek()
    try await database.writer.write { db in
      try insert(
        db, "foods",
        json: """
          [{"id":"oats","user_id":"\(user)","name":"Oats","kcal_100g":370,"protein_100g":13,"carbs_100g":60,"fat_100g":7,
            "fiber_100g":10,"default_grams":60,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
            "micros":[],"substance":null,"abv":null,"serving":null,"kcal_auto":false}]
          """)
    }
    try database.logEntry(day: "2026-11-06", name: "Oats", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 52.3)], now: now)
    let names = { (text: String) in
      ((try object(text))["food_entries"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
    }
    let text = try await database.rawExport(from: "2026-11-06", to: "2026-11-06", now: now)
    #expect(try names(text).contains("Oats") && text.contains("\"grams\": 52.3"))
  }

  @Test func aColumnAddedLaterShowsUpByItself() async throws {
    let database = try gymWeek()
    try await database.writer.write { try $0.execute(sql: "ALTER TABLE intake_routine_skips ADD COLUMN added_later TEXT DEFAULT 'kept'") }
    let json = try object(try await database.rawExport(from: "2026-11-05", to: "2026-11-05", now: now))
    #expect((json["intake_routine_skips"] as? [[String: Any]])?.first?["added_later"] as? String == "kept")
  }
}
