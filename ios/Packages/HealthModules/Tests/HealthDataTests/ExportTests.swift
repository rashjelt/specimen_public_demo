// Step 8c: Food → Export's data from the phone's database (NightTests'
// night out: beers, a coffee, a pouch, Oura nights): the range's meals,
// the night after with its inputs, the intake log and the night out; a
// "Not saved" meal left out; Copy this meal as JSON.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let now = Timestamp.parse("2026-11-08T10:00:00Z")!

private func object(_ doc: ExportDoc) throws -> [String: Any] {
  try #require(try JSONSerialization.jsonObject(with: Data(Export.json(doc).utf8)) as? [String: Any])
}

@Suite struct ExportTests {
  @Test func aDayWithItsNightAndLogs() async throws {
    let database = try barNight()
    let doc = try await database.exportDoc(from: "2026-11-06", to: "2026-11-06", now: now)
    let json = try object(doc)
    #expect(json["generated_at"] as? String == "2026-11-08T10:00:00.000Z")
    #expect((json["range"] as? [String: Any])?["days"] as? Int == 1)
    // No targets saved: the default deficit.
    #expect((json["targets"] as? [String: Any])?["deficit_kcal"] as? Int == 300)
    let days = try #require(json["days"] as? [[String: Any]])
    #expect(days.count == 1)
    let day = days[0]
    #expect((day["meals"] as? [[String: Any]])?.map { $0["name"] as? String } == ["Dinner", "Beer", "Beer"])
    #expect(day["first_meal"] as? String == "17:00" && day["last_meal"] as? String == "17:00")
    #expect(day["alcohol_g"] as? Double == 24.47)
    // The Oura night after (wakes on the 7th), marked, with what came before it.
    let night = try #require(day["night_after"] as? [String: Any])
    #expect(night["source"] as? String == "oura" && night["wake_day"] as? String == "2026-11-07" && night["marked"] as? Bool == true)
    let inputs = try #require(night["inputs"] as? [String: Any])
    #expect(inputs["drinks"] as? Int == 2 && inputs["caffeine_mg"] as? Int == 80 && inputs["nicotine_units"] as? Int == 1)
    #expect(inputs["est_bac_at_sleep_onset_permille"] is Double)
    // The coffee and the pouch of that food day; the night out.
    #expect((json["intake"] as? [[String: Any]])?.map { $0["name"] as? String } == ["Coffee", "ZYN"])
    #expect((json["nights_out"] as? [[String: Any]])?.first?["started_at"] as? String == "2026-11-06T16:00:00+00:00")
    #expect(doc.daysLogged == 1)
    #expect(Export.csv(doc, .meal).split(separator: "\n").count == 4)
  }

  @Test func aMealJustLoggedIsIn() async throws {
    let database = try barNight()
    try await database.writer.write { db in
      try insert(
        db, "foods",
        json: """
          [{"id":"oats","user_id":"\(user)","name":"Oats","kcal_100g":370,"protein_100g":13,"carbs_100g":60,"fat_100g":7,
            "fiber_100g":10,"default_grams":60,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g",
            "micros":[],"substance":null,"abv":null,"serving":null,"kcal_auto":false}]
          """)
    }
    try database.logEntry(day: "2026-11-06", name: "Oats", mealId: nil, items: [MealItemInput(foodId: "oats", grams: 50)], now: now)
    let doc = try await database.exportDoc(from: "2026-11-06", to: "2026-11-06", now: now)
    #expect(doc.days.first?.meals.map(\.name).contains("Oats") == true)
  }

  @Test func copyThisMealAsJSON() throws {
    let database = try barNight()
    let doc = try #require(try database.exportMeal(id: "m1", now: now))
    let json = try object(doc)
    #expect((json["range"] as? [String: Any])?["from"] as? String == "2026-11-06")
    let days = try #require(json["days"] as? [[String: Any]])
    #expect((days.first?["meals"] as? [[String: Any]])?.map { $0["name"] as? String } == ["Dinner"])
    // Copy this meal as JSON: no logs, nights or sleep.
    #expect(json["intake"] == nil && json["nights_out"] == nil && days.first?["night_after"] == nil)
    #expect(try database.exportMeal(id: "nope") == nil)
  }
}
