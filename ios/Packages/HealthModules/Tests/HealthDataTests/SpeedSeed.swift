// A year of made-up logs and sleep, larger than the phone holds today, so
// the readouts' speed and their output can be checked on data that has
// grown (the speed audit, 2026-11-12). Deterministic: the same rows every run.
import Foundation
import GRDB
import HealthCore

@testable import HealthData

enum SpeedSeed {
  static let user = "00000000-0000-0000-0000-000000000001"
  /// 2026-11-12 12:00 in Helsinki.
  static let now = Date(timeIntervalSince1970: 1_794_477_600)
  static let days = 365

  static func iso(_ ms: Double) -> String { isoString(ms: ms) }

  /// Fills `database` with `days` days ending today.
  static func fill(_ database: LocalDatabase, days: Int = days) throws {
    let nowMs = epochMs(now)
    let stamp = "2026-11-12T07:00:00+00:00"
    try database.writer.write { db in
      // 400 foods: every 10th a drink or caffeine food, every 40th archived.
      for f in 0..<400 {
        let substance: String? = f % 10 == 0 ? (f % 20 == 0 ? "alcohol" : "caffeine") : (f % 33 == 0 ? "supplement" : nil)
        try db.execute(
          sql: """
            INSERT INTO foods (id, user_id, name, kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, default_grams, archived,
              created_at, unit, micros, substance, abv, serving, kcal_auto, deleted_at, updated_at, change_xid)
            VALUES (?, ?, ?, ?, 5, 10, 3, 1, 100, ?, ?, ?, ?, ?, ?, ?, 1, NULL, ?, 1)
            """,
          arguments: [
            "food-\(f)", user, "Food \(f)", 50 + f % 300, f % 40 == 7, stamp, substance == "alcohol" ? "ml" : "g",
            f % 3 == 0 ? #"[{"key":"vitamin_c","name":"Vitamin C","unit":"mg","amount":\#(f % 50)}]"# : "[]",
            substance, substance == "alcohol" ? 4.7 : nil, substance == nil ? nil : 330, stamp,
          ])
      }
      for p in 0..<20 {
        let substance = ["caffeine", "nicotine", "supplement"][p % 3]
        try db.execute(
          sql: """
            INSERT INTO intake_products (id, user_id, substance, name, unit, default_dose, content, strength, strength_unit, archived,
              position, created_at, deleted_at, updated_at, change_xid)
            VALUES (?, ?, ?, ?, 'cup', 1, '[]', 80, 'mg', ?, ?, ?, NULL, ?, 1)
            """, arguments: ["prod-\(p)", user, substance, "Product \(p)", p == 19, p, stamp, stamp])
      }
      for d in 0..<days {
        let day = FoodDay.addDays(FoodDay.foodDayKey(now), -d)
        let noon = epochMs(FoodDay.instant(day, 12, 0))
        // Four meals of three items; one item a drink or caffeine food.
        for m in 0..<4 {
          let id = "entry-\(d)-\(m)"
          let at = noon + Double(m - 1) * 4 * Stats.hourMs
          guard at <= nowMs else { continue }
          try db.execute(
            sql: """
              INSERT INTO food_entries (id, user_id, day, name, meal_id, eaten_at, created_at, routine, updated_at, change_xid)
              VALUES (?, ?, ?, ?, NULL, ?, ?, NULL, ?, 1)
              """, arguments: [id, user, day, "Meal \(m)", iso(at), iso(at), stamp])
          for i in 0..<3 {
            let food = (d * 7 + m * 3 + i * 10) % 400
            let f = i == 0 ? (d + m) % 40 * 10 : food
            try db.execute(
              sql: """
                INSERT INTO food_entry_items (id, user_id, entry_id, food_id, position, name, grams, kcal_100g, protein_100g, carbs_100g,
                  fat_100g, fiber_100g, unit, micros_100, abv, substance, serving, updated_at, change_xid)
                SELECT ?, ?, ?, id, ?, name, 150, kcal_100g, 5, 10, 3, 1, unit, micros, abv, substance, serving, ?, 1 FROM foods WHERE id = ?
                """, arguments: ["item-\(d)-\(m)-\(i)", user, id, i, stamp, "food-\(f)"])
          }
        }
        // Four intake logs a day.
        for k in 0..<4 {
          let at = noon + Double(k - 2) * 2 * Stats.hourMs
          guard at <= nowMs else { continue }
          let p = (d + k) % 18
          try db.execute(
            sql: """
              INSERT INTO intake_entries (id, user_id, substance, product_id, name, unit, dose, content, strength, strength_unit,
                taken_at, created_at, routine, updated_at, change_xid)
              VALUES (?, ?, ?, ?, ?, 'cup', 1, '[]', 80, 'mg', ?, ?, NULL, ?, 1)
              """,
            arguments: ["intake-\(d)-\(k)", user, ["caffeine", "nicotine", "supplement"][p % 3], "prod-\(p)", "Product \(p)",
              iso(at), iso(at), stamp])
        }
        // Sleep the night before `day`, from Oura.
        let bed = epochMs(FoodDay.instant(FoodDay.addDays(day, -1), 23, 0))
        guard bed + 8 * Stats.hourMs <= nowMs else { continue }
        try db.execute(
          sql: """
            INSERT INTO oura_daily (user_id, day, sleep_score, readiness_score, hrv_avg, lowest_hr, avg_hr, total_sleep_s, deep_s, rem_s,
              efficiency, latency_s, bedtime_start, bedtime_end, raw, synced_at, updated_at, change_xid)
            VALUES (?, ?, 80, 75, ?, 50, 55, 27000, 5000, 6000, 90, 600, ?, ?, '{}', ?, ?, 1)
            """, arguments: [user, day, 40 + d % 20, iso(bed), iso(bed + 8 * Stats.hourMs), stamp, stamp])
        // A night out every Saturday-ish (every 7th day), ended by the sleep.
        if d % 7 == 2 {
          let start = epochMs(FoodDay.instant(FoodDay.addDays(day, -1), 20, 0))
          try db.execute(
            sql: """
              INSERT INTO nights (id, user_id, day, started_at, ended_at, resumed_at, end_at, end_source, confirmed_at, no_sleep,
                created_at, updated_at, change_xid)
              VALUES (?, ?, ?, ?, NULL, NULL, NULL, NULL, NULL, 0, ?, ?, 1)
              """, arguments: ["night-\(d)", user, FoodDay.addDays(day, -1), iso(start), iso(start), stamp])
        }
      }
      // No profile row: Settings → Substances' defaults (all on, Night Out too).
    }
    try fillTraining(database, days: days)
  }

  /// Train (2026-11-12): 60 exercises, 4 templates of 6 (one archived),
  /// 5 workouts a week of 6 exercises × 5 sets (1 warm-up), about 7 800
  /// sets a year; every 4th workout swaps in an exercise on no template.
  static func fillTraining(_ database: LocalDatabase, days: Int) throws {
    let stamp = "2026-11-12T07:00:00+00:00"
    let nowMs = epochMs(now)
    try database.writer.write { db in
      for e in 0..<60 {
        try db.execute(
          sql: """
            INSERT INTO exercises (id, user_id, name, muscle_group, equipment, is_dumbbell, increment_kg, created_at, rest_seconds,
              note, secondary_muscles, updated_at, change_xid)
            VALUES (?, ?, ?, ?, 'barbell', ?, 2.5, ?, 120, NULL, ?, ?, 1)
            """,
          arguments: [
            "ex-\(e)", user, "Exercise \(e)", Muscles.all[e % 12], e % 5 == 0, stamp,
            e % 3 == 0 ? #"["\#(Muscles.all[(e + 1) % 12])"]"# : nil, stamp,
          ])
      }
      for t in 0..<4 {
        try db.execute(
          sql: "INSERT INTO workout_templates (id, user_id, name, created_at, updated_at, change_xid, archived) VALUES (?, ?, ?, ?, ?, 1, ?)",
          arguments: ["tpl-\(t)", user, "Template \(t)", "2025-01-0\(t + 1)T07:00:00+00:00", stamp, t == 3])
        for k in 0..<6 {
          try db.execute(
            sql: """
              INSERT INTO template_exercises (id, user_id, template_id, exercise_id, position, target_sets, rep_low, rep_high, updated_at,
                change_xid)
              VALUES (?, ?, ?, ?, ?, 4, 8, 12, ?, 1)
              """, arguments: ["te-\(t)-\(k)", user, "tpl-\(t)", "ex-\(t * 6 + k)", k, stamp])
        }
      }
      var n = 0
      for d in stride(from: days - 1, through: 0, by: -1) where [0, 1, 3, 4, 5].contains(d % 7) {
        let day = FoodDay.addDays(FoodDay.foodDayKey(now), -d)
        let start = epochMs(FoodDay.instant(day, 17, 0))
        guard start <= nowMs else { continue }
        let t = n % 3
        let id = "ws-\(d)"
        try db.execute(
          sql: """
            INSERT INTO workout_sessions (id, user_id, template_id, performed_at, notes, created_at, started_at, finished_at, plan,
              exercise_ids, updated_at, change_xid)
            VALUES (?, ?, ?, ?, NULL, ?, ?, ?, NULL, NULL, ?, 1)
            """,
          arguments: [id, user, "tpl-\(t)", iso(start), iso(start), iso(start), iso(start + Stats.hourMs), stamp])
        for k in 0..<6 {
          let ex = n % 4 == 0 && k == 5 ? "ex-\(30 + n % 30)" : "ex-\(t * 6 + k)"
          for j in 0..<5 {
            let pos = k * 5 + j
            try db.execute(
              sql: """
                INSERT INTO sets (id, user_id, session_id, exercise_id, position, reps, weight_kg, is_warmup, rir, created_at, done_at,
                  updated_at, change_xid)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
                """,
              arguments: [
                "set-\(d)-\(pos)", user, id, ex, pos, 6 + (n + j) % 7, 20 + Double((n + k * 3) % 40) * 2.5, j == 0,
                j == 0 ? nil : (n + j) % 4, iso(start), iso(start + Double(pos) * 120_000), stamp,
              ])
          }
        }
        n += 1
      }
    }
  }
}
