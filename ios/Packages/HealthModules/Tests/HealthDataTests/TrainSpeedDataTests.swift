// Train's speed fixes (2026-11-12) give what the queries they replaced
// gave: each test keeps the old version as the reference, on 120 days of
// the speed seed's workouts (`SpeedGolden` covers whole readouts).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

@Suite struct TrainSpeedDataTests {
  static func seeded() throws -> LocalDatabase {
    let database = try memoryDatabase()
    // A set whose exercise is gone can't be made since step 3 (the phone's
    // foreign keys refuse it), so the seed has none.
    try SpeedSeed.fillTraining(database, days: 120)
    return database
  }

  /// The old recent sessions: one sets query per session.
  static func oldRecent(_ db: Database) throws -> [SessionSummaryRow] {
    try Row.fetchAll(
      db,
      sql: """
        SELECT w.id, w.performed_at, t.name AS template_name FROM workout_sessions w
        LEFT JOIN workout_templates t ON t.id = w.template_id ORDER BY julianday(w.performed_at) DESC LIMIT 12
        """
    ).map { s in
      let id: String = s["id"]
      let sets = try Row.fetchAll(db, sql: "SELECT reps, weight_kg, is_warmup, rir FROM sets WHERE session_id = ?", arguments: [id])
        .map(Readouts.metricSet)
      return SessionSummaryRow(
        id: id, performedAt: (s["performed_at"] as String?).flatMap(Timestamp.parse), templateName: s["template_name"],
        workingSets: Strength.workingSets(sets).count, volumeLoad: Strength.volumeLoad(sets))
    }
  }

  /// The old other exercises: a COUNT subquery per exercise.
  static func oldOthers(_ db: Database) throws -> [ExerciseWithSets] {
    try Row.fetchAll(
      db,
      sql: """
        SELECT e.*, (SELECT COUNT(*) FROM sets s WHERE s.exercise_id = e.id) AS set_count FROM exercises e
        WHERE EXISTS (SELECT 1 FROM sets s WHERE s.exercise_id = e.id)
          AND NOT EXISTS (SELECT 1 FROM template_exercises te WHERE te.exercise_id = e.id) ORDER BY e.name
        """
    ).map { ExerciseWithSets(exercise: Readouts.exercise($0), setCount: $0["set_count"]) }
  }

  /// The old month's sets: each set's exercise read and its muscles worked out.
  static func oldMonthSets(_ db: Database, foodToday: String) throws -> [TaggedSet] {
    let monthStart = FoodDay.start(of: FoodDay.addDays(foodToday, -(Muscles.HardSetSpan.month.days - 1)))
    return try Row.fetchAll(
      db,
      sql: """
        SELECT w.performed_at, s.is_warmup, e.* FROM workout_sessions w JOIN sets s ON s.session_id = w.id
        JOIN exercises e ON e.id = s.exercise_id WHERE julianday(w.performed_at) >= julianday(?)
        """, arguments: [isoString(ms: epochMs(monthStart))]
    ).compactMap { r -> TaggedSet? in
      guard let date = (r["performed_at"] as String?).flatMap(Timestamp.parse) else { return nil }
      return TaggedSet(muscles: Readouts.exercise(r).muscles, isWarmup: r["is_warmup"], date: date)
    }
  }

  @Test func theTrainTabsPartsAsBefore() throws {
    let database = try Self.seeded()
    try database.writer.read { db in
      let library = try Readouts.exercises(db)
      let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      let recent = try Readouts.recentSessions(db)
      #expect(recent.count == 12)
      let oldRecent = try Self.oldRecent(db)
      #expect(recent == oldRecent)
      let others = try Readouts.yourExercises(db, library: library).others
      #expect(!others.isEmpty)
      let oldOthers = try Self.oldOthers(db)
      #expect(others == oldOthers)
      for back in [0, 20, 200] {
        let day = FoodDay.addDays(FoodDay.foodDayKey(SpeedSeed.now), -back)
        let new = try Readouts.monthSets(db, foodToday: day, known: byId)
        let old = try Self.oldMonthSets(db, foodToday: day)
        #expect(new == old)
      }
      let templates = try Readouts.templates(db, known: byId)
      let plain = try Readouts.templates(db)
      #expect(templates == plain)
    }
  }

  @Test func noWorkoutsYet() throws {
    let database = try memoryDatabase()
    try database.writer.read { db in
      let recent = try Readouts.recentSessions(db)
      let others = try Readouts.yourExercises(db, library: []).others
      #expect(recent.isEmpty && others.isEmpty)
    }
  }

  /// A workout's exercises by its sets, grouped once, against the workout's
  /// own sets read one exercise at a time.
  @Test func aWorkoutsRowsAsBefore() throws {
    let database = try Self.seeded()
    try database.writer.read { db in
      for id in try String.fetchAll(db, sql: "SELECT id FROM workout_sessions ORDER BY julianday(performed_at) DESC LIMIT 5") {
        let screen = try #require(try Readouts.session(db, id: id, now: SpeedSeed.now))
        for ex in screen.library {
          let ids = try String.fetchAll(
            db, sql: "SELECT id FROM sets WHERE session_id = ? AND exercise_id = ? ORDER BY position", arguments: [id, ex.id])
          #expect(ex.existingRows.map(\.id) == ids)
        }
      }
    }
  }
}
