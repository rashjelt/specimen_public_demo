// The Train tab read from the phone's database (TrainReadouts.swift has the
// types and rows): templates, recent sessions, your exercises, hard sets,
// the deload check and getHealth's HRV readiness.
import Foundation
import GRDB
import HealthCore

extension Readouts {
  // MARK: - The Train tab

  static func trainHome(_ db: Database, now: Date) throws -> TrainHome {
    let library = try exercises(db)
    let byId = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let templates = try templates(db, known: byId)
    let lastUsedId = try String.fetchOne(
      db,
      sql: """
        SELECT w.template_id FROM workout_sessions w JOIN workout_templates t ON t.id = w.template_id
        WHERE NOT t.archived ORDER BY julianday(w.performed_at) DESC LIMIT 1
        """)
    let foodToday = FoodDay.foodDayKey(now)
    // The deload check: its 12 completed weeks and this one, and the HRV readiness.
    let sets = try deloadSets(db, from: sinceIso(now, days: Double((Deload.readWeeks + 1) * 7)), to: nil)
    let today = FoodDay.dayKey(now)
    let health = try hrv(db, fromDay: FoodDay.addDays(today, -70), now: now)
    let yours = try yourExercises(db, library: library)
    return TrainHome(
      templates: templates, lastUsedId: lastUsedId, recent: try recentSessions(db), onTemplate: yours.onTemplate,
      others: yours.others,
      library: library, hardSets: Muscles.hardSets(try monthSets(db, foodToday: foodToday, known: byId), today: foodToday),
      deload: Deload.hint(sets: sets, today: today, hrv: health.status?.status), hrv: health.status?.status,
      hrvSource: health.status?.source, ouraConnected: health.oura)
  }

  /// Recent sessions: 12, newest first, with their template, working sets
  /// and volume. Their sets in one read (one pass over `sets`, not one per
  /// session), in the table's order as before.
  static func recentSessions(_ db: Database) throws -> [SessionSummaryRow] {
    let heads = try Row.fetchAll(
      db,
      sql: """
        SELECT w.id, w.performed_at, t.name AS template_name FROM workout_sessions w
        LEFT JOIN workout_templates t ON t.id = w.template_id ORDER BY julianday(w.performed_at) DESC LIMIT 12
        """)
    guard !heads.isEmpty else { return [] }
    let ids = heads.map { $0["id"] as String }
    var setsBySession: [String: [MetricSet]] = [:]
    var volumeBySession: [String: Double] = [:]
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT s.session_id, s.reps, s.weight_kg, s.is_warmup, s.rir, e.equipment, e.name FROM sets s
        LEFT JOIN exercises e ON e.id = s.exercise_id WHERE s.session_id IN (\(databaseQuestionMarks(count: ids.count)))
        """,
      arguments: StatementArguments(ids))
    {
      let set = metricSet(r)
      setsBySession[r["session_id"], default: []].append(set)
      volumeBySession[r["session_id"], default: 0] += Strength.volumeLoad([set], factor: loadFactor(r))
    }
    var recent: [SessionSummaryRow] = []
    for s in heads {
      let id: String = s["id"]
      let sets = setsBySession[id] ?? []
      recent.append(
        SessionSummaryRow(
          id: id, performedAt: (s["performed_at"] as String?).flatMap(Timestamp.parse), templateName: s["template_name"],
          workingSets: Strength.workingSets(sets).count, volumeLoad: volumeBySession[id] ?? 0))
    }
    return recent
  }

  /// Train → Your exercises (2026-11-18): every exercise on a template
  /// (archived ones too), with its sets or 0, and the other exercises with
  /// history, on no template. One GROUP BY counts every exercise's sets in
  /// a single pass (a subquery per exercise read every set again);
  /// `library` is every exercise by name, so both lists are too.
  static func yourExercises(_ db: Database, library: [TrainExercise]) throws
    -> (onTemplate: [ExerciseWithSets], others: [ExerciseWithSets])
  {
    var counts: [String: Int] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT exercise_id, COUNT(*) AS n FROM sets GROUP BY exercise_id") {
      counts[r["exercise_id"]] = r["n"]
    }
    let onTemplate = Set(try String.fetchAll(db, sql: "SELECT DISTINCT exercise_id FROM template_exercises"))
    var lists: (onTemplate: [ExerciseWithSets], others: [ExerciseWithSets]) = ([], [])
    for e in library {
      if onTemplate.contains(e.id) {
        lists.onTemplate.append(ExerciseWithSets(exercise: e, setCount: counts[e.id] ?? 0))
      } else if let n = counts[e.id] {
        lists.others.append(ExerciseWithSets(exercise: e, setCount: n))
      }
    }
    return lists
  }

  /// Hard sets per muscle: the sets of the last 30 food days.
  /// Each set takes its exercise's muscles from `known` (worked out once
  /// per exercise, not once per set); a set whose exercise is gone is left
  /// out, as the join to exercises did.
  static func monthSets(_ db: Database, foodToday: String, known: [String: TrainExercise]) throws -> [TaggedSet] {
    let monthStart = FoodDay.start(of: FoodDay.addDays(foodToday, -(Muscles.HardSetSpan.month.days - 1)))
    var dates: [String: Date] = [:]
    return try Row.fetchAll(
      db,
      sql: """
        SELECT w.performed_at, s.is_warmup, s.exercise_id FROM workout_sessions w JOIN sets s ON s.session_id = w.id
        WHERE julianday(w.performed_at) >= julianday(?)
        """, arguments: [isoString(ms: epochMs(monthStart))]
    ).compactMap { r -> TaggedSet? in
      guard let ex = known[r["exercise_id"] as String], let text = r["performed_at"] as String? else { return nil }
      if dates[text] == nil { dates[text] = Timestamp.parse(text) }
      guard let date = dates[text] else { return nil }
      return TaggedSet(muscles: ex.muscles, isWarmup: r["is_warmup"], date: date)
    }
  }

  /// Every logged set of sessions in [from, to), flat.
  static func deloadSets(_ db: Database, from: String, to: String?) throws -> [DeloadSet] {
    try Row.fetchAll(
      db,
      sql: """
        SELECT w.performed_at, s.exercise_id, s.reps, s.weight_kg, s.is_warmup, s.rir
        FROM workout_sessions w JOIN sets s ON s.session_id = w.id
        WHERE julianday(w.performed_at) >= julianday(?) AND (? IS NULL OR julianday(w.performed_at) < julianday(?))
        """, arguments: [from, to, to]
    ).map { r in
      DeloadSet(
        date: r["performed_at"], exerciseId: r["exercise_id"], reps: Double(r["reps"] as Int), weightKg: r["weight_kg"],
        isWarmup: r["is_warmup"], rir: (r["rir"] as Int?).map(Double.init))
    }
  }

  // MARK: - HRV readiness (getHealth's hrv)

  struct HealthHrv {
    let status: (status: HrvStatus, source: Device)?
    let oura: Bool
  }

  static func zonedIso(_ day: String) -> String { isoString(ms: epochMs(FoodDay.instant(day, 0, 0))) }

  static func hrv(_ db: Database, fromDay: String, now: Date) throws -> HealthHrv {
    let sleep = try sleepNights(db, fromDay: fromDay, now: now)
    return HealthHrv(
      status: Readiness.hrvStatus(sleep.oura, today: FoodDay.dayKey(now)).map { ($0, .oura) }, oura: !sleep.oura.isEmpty)
  }

  /// Times that keep a night on.
  static func logTimes(_ db: Database, since: String) throws -> [String] {
    var food: [String: (eatenAt: String?, substances: [String?])] = [:]
    var order: [String] = []
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT e.id, e.eaten_at, i.substance, i.id AS item_id FROM food_entries e LEFT JOIN food_entry_items i ON i.entry_id = e.id
        WHERE julianday(e.eaten_at) >= julianday(?) ORDER BY julianday(e.eaten_at), e.id
        """, arguments: [since])
    {
      let id: String = r["id"]
      if food[id] == nil {
        food[id] = (r["eaten_at"], [])
        order.append(id)
      }
      if (r["item_id"] as String?) != nil { food[id]!.substances.append(r["substance"]) }
    }
    let intake = try Row.fetchAll(
      db,
      sql: """
        SELECT substance, taken_at FROM intake_entries WHERE substance IN ('caffeine', 'nicotine')
        AND julianday(taken_at) >= julianday(?) ORDER BY julianday(taken_at), id
        """, arguments: [since]
    ).map { (substance: $0["substance"] as String, takenAt: $0["taken_at"] as String) }
    return NightsOut.logTimes(food: order.map { food[$0]! }, intake: intake)
  }
}
