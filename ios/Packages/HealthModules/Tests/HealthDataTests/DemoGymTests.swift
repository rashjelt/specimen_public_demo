// The demo's workouts look trained (2026-11-29): accessories progress,
// sessions take a real session's time. Expected values worked by hand.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let appFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("HealthApp")

@Suite struct DemoGymTests {
  /// By hand: a 15 kg × 12 face pull is an Epley 1RM of 15 × 1.4 = 21.
  /// Grown 31.5 %: 27.615; the heaviest 5 kg step for 10 reps is
  /// 27.615 / (1 + 10/30) = 20.7 → 20 kg, for 30 × (27.615/20 − 1) = 11.4 → 11.
  /// Ungrown it stays 15 × 12. A 6 kg × 12 lateral raise grown 10 %: 9.24,
  /// 6.93 → 6 kg (2 kg steps), 16.2 reps capped at 12 + 2 = 14.
  @Test func accessoryProgression() {
    #expect(Demo.accessory(kg: 15, reps: 12, step: 5, gain: 0.315) == (20, 11))
    #expect(Demo.accessory(kg: 15, reps: 12, step: 5, gain: 0) == (15, 12))
    #expect(Demo.accessory(kg: 6, reps: 12, step: 2, gain: 0.1) == (6, 14))
    // Bodyweight: 12 + floor(0.315 × 12) = 15 reps.
    #expect(Demo.accessory(kg: 0, reps: 12, step: 2.5, gain: 0.315) == (0, 15))
  }

  /// Today's pills count Monday to Sunday against her 5 gym days (they
  /// read 7 of 6 on a Sunday, 2026-11-29): whatever day the demo ends on,
  /// today has a session and the week no more than 5, in turn.
  @Test func todaysWeekHoldsHerGymDays() throws {
    let tables = try FoodTablesFile(path: appFolder.appendingPathComponent("FoodTables.sqlite").path)
    let per100 = try DemoLibrary.tableFoods(tables).mapValues(\.per100)
    #expect(Demo.gymDaysPerWeek == 5)
    for k in 0..<7 {
      let now = Timestamp.parse("2026-11-23T15:00:00Z")!.addingTimeInterval(Double(k) * 86_400)
      let year = DemoYear(
        .woman, today: FoodDay.foodDayKey(now), now: now, per100: per100, drinks: DemoLibrary.drinks.map(DemoLibrary.serving))
      let week = year.days.suffix(k + 1).compactMap(\.gym)
      #expect(year.days.last?.gym != nil && week.count <= 5, "weekday \(k): \(week.count) sessions")
      // In turn, today's included: each session the template after the one before.
      let names = DemoProfile.woman.templates.map(\.name)
      let order = year.days.compactMap(\.gym?.template).map { names.firstIndex(of: $0)! }
      #expect(zip(order, order.dropFirst()).allSatisfy { ($0 + 1) % names.count == $1 }, "weekday \(k)")
    }
  }

  @Test func sessionsLookTrained() throws {
    let tables = try FoodTablesFile(path: appFolder.appendingPathComponent("FoodTables.sqlite").path)
    let now = Timestamp.parse("2026-11-21T12:00:00Z")!
    let database = try LocalDatabase(userId: Demo.userId, writer: DatabaseQueue())
    try Demo.fill(database, foodTables: tables, now: now)
    // Hard sets by the templates, push, pull and legs in turn on 5 days a
    // week (2026-11-29), so each template 5/3 times a week. By hand, a
    // secondary muscle half a set (squat's glutes 0.75), per push + pull +
    // legs day, then × 5/3, less a skipped session:
    // glutes 1.5 (leg press) + 2 (hip abduction) + 6.25 (hip thrust 3, squat
    //   2.25, Romanian deadlift 0.5 × 2) = 9.75, 16.25 (18.75 before);
    // hamstrings 3 (lying curl) + 6.5 (Romanian deadlift 2, seated curl 3,
    //   hip thrust 1.5) = 9.5, 15.8 (17.5 before);
    // side delts 5.5 (lateral raise 4, overhead press 1.5) + 2 = 7.5, 12.5 (10.8);
    // rear delts 6 (face pull 4, seated row 2), 10 (11.7);
    // chest 8 (incline 4, fly 4), 13.3 (11.7);
    // back 8 (pulldown 2, row 4, face pull 2), 13.3 (15.8);
    // triceps 6.5 (pushdown 3, incline 2, overhead press 1.5), 10.8;
    // quads 9 (leg press 3; squat 3, leg extension 3), 15.
    // Leg-heavy: quads, hamstrings and glutes over the month above chest,
    // triceps and the other upper muscles but back; nothing over the month
    // under 9. A week holds a template once or twice, so it swings more.
    let hardSets = try database.writer.read { try Readouts.trainHome($0, now: now) }.hardSets
    let month = Dictionary(uniqueKeysWithValues: hardSets.map { ($0.group, $0.month.sets) })
    // The hand sums, with room for a skipped session or a sixth turn in the 30 days.
    for (group, sets) in [
      ("Glutes", 16.25), ("Hamstrings", 15.8), ("Side delts", 12.5), ("Rear delts", 10), ("Chest", 13.3), ("Back", 13.3),
      ("Triceps", 10.8), ("Quads", 15),
    ] {
      #expect((sets - 2.5...sets + 1.5).contains(month[group]!), "\(group): \(month[group]!), by hand \(sets)")
    }
    for l in ["Quads", "Hamstrings", "Glutes"] {
      for u in ["Chest", "Front delts", "Side delts", "Rear delts", "Biceps", "Triceps"] {
        #expect(month[l]! > month[u]!, "\(l) \(month[l]!) vs \(u) \(month[u]!)")
      }
    }
    for m in hardSets where m.group != "Forearms" {
      #expect((9...20).contains(m.month.sets) && (6...22).contains(m.week.sets), "\(m.group): \(m.week.sets), \(m.month.sets)")
    }
    try database.writer.read { db in
      // From 45 min to the longest span meals keep clear of.
      let minutes = try Double.fetchAll(
        db,
        sql: """
          SELECT (julianday(finished_at) - julianday(performed_at)) * 1440 FROM workout_sessions WHERE finished_at IS NOT NULL
          """)
      #expect(!minutes.isEmpty)
      #expect(minutes.allSatisfy { (45...DemoYear.gymMinutes).contains($0) }, "\(minutes.min()!)–\(minutes.max()!) min")
      // Every weighted exercise's working weight moves over the year.
      let still = try String.fetchAll(
        db,
        sql: """
          SELECT e.name FROM sets s JOIN exercises e ON e.id = s.exercise_id
          WHERE NOT s.is_warmup AND s.weight_kg > 0 GROUP BY e.id HAVING MIN(s.weight_kg) = MAX(s.weight_kg)
          """)
      #expect(still.isEmpty, "never heavier all year: \(still)")
      // Answer 6a (2026-12-07): accessories at 10 reps, RIR 2, so every
      // weighted exercise's e1RM chart keeps its points under reps + RIR ≤ 12.
      // Progression climbs to 12 reps before the weight steps up, so those
      // sessions drop out: the lowest, face pull, kept 30 of 74 (2026-12-08).
      var byKey: [String: [MetricSet]] = [:]
      for r in try Row.fetchAll(
        db,
        sql: """
          SELECT e.name, s.session_id, s.reps, s.weight_kg, s.is_warmup, s.rir FROM sets s
          JOIN exercises e ON e.id = s.exercise_id WHERE s.weight_kg > 0
          """)
      {
        byKey["\(r["name"] as String)|\(r["session_id"] as String)", default: []].append(
          MetricSet(reps: r["reps"], weightKg: r["weight_kg"], isWarmup: r["is_warmup"], rir: r["rir"]))
      }
      var counted: [String: (with: Int, all: Int)] = [:]
      for (key, sets) in byKey {
        let name = String(key.split(separator: "|")[0])
        let c = counted[name] ?? (0, 0)
        counted[name] = (c.with + (Strength.sessionE1rm(sets) == nil ? 0 : 1), c.all + 1)
      }
      #expect(!counted.isEmpty)
      for (name, c) in counted {
        #expect(Double(c.with) >= 0.3 * Double(c.all), "\(name): an e1RM in \(c.with) of \(c.all) sessions")
      }
    }
  }
}
