// Train's screens (step 3), read from the phone's database: Train,
// a workout, an exercise's history and the templates, assembled with HealthCore's ports
// (the Train tab in TrainHomeReadouts.swift, a workout and its history in
// TrainWorkoutReadouts.swift).
// The HRV readiness behind the deload check and the readiness note is
// getHealth's: Oura's nights, marked by alcohol and nicotine, against
// their own baseline.
import Foundation
import GRDB
import HealthCore

public struct TrainExercise: Sendable, Equatable, Identifiable {
  public let id: String
  public let name: String
  public let muscleGroup: String
  /// nil: guessed from the name.
  public let secondary: [String]?
  public let equipment: String
  public let isDumbbell: Bool
  public let incrementKg: Double
  public let restSeconds: Int
  public let note: String?
  public let muscles: ExerciseMuscles

  public var musclesText: String { Muscles.text(muscles) }
}

public struct TemplateRow: Sendable, Equatable, Identifiable {
  /// template_exercises.id
  public let id: String
  public let position: Int
  public let targetSets: Int
  public let repLow: Int
  public let repHigh: Int
  public let exercise: TrainExercise
}

public struct TrainTemplate: Sendable, Equatable, Identifiable {
  public let id: String
  public let name: String
  public let items: [TemplateRow]
  /// Archive template (2026-11-12): off Train's chips until restored.
  public let archived: Bool
}

public struct SessionSummaryRow: Sendable, Equatable, Identifiable {
  public let id: String
  public let performedAt: Date?
  /// The workout's template, nil without one (or once it was deleted).
  public let templateName: String?
  public let workingSets: Int
  public let volumeLoad: Double
}

public struct ExerciseWithSets: Sendable, Equatable, Identifiable {
  public let exercise: TrainExercise
  public let setCount: Int
  public var id: String { exercise.id }
}

/// The Train tab.
public struct TrainHome: Sendable, Equatable {
  /// Every template, oldest first, archived ones too.
  public let templates: [TrainTemplate]
  /// The template of the newest workout that has one still there and not
  /// archived; nil before any (then the oldest is chosen).
  public let lastUsedId: String?
  public let recent: [SessionSummaryRow]
  /// Exercises on a template (archived ones too), by name, with their sets
  /// (0 for one not done yet).
  public let onTemplate: [ExerciseWithSets]
  /// Exercises with sets that are on no template.
  public let others: [ExerciseWithSets]
  /// Every exercise, by name (the template editor's picker).
  public let library: [TrainExercise]
  /// Hard sets per muscle by food day: the week and the month's weekly
  /// average.
  public let hardSets: [MuscleHardSets]
  public let deload: DeloadResult
  public let hrv: HrvStatus?
  public let hrvSource: Device?
  public let ouraConnected: Bool

  /// The chips: the templates not archived.
  public var active: [TrainTemplate] { templates.filter { !$0.archived } }
  public var archived: [TrainTemplate] { templates.filter(\.archived) }

  /// The template Train shows: the one picked if it's still there, else
  /// the last one used, else the oldest; never an archived one.
  public func chosen(_ picked: String?) -> TrainTemplate? {
    let active = active
    for id in [picked, lastUsedId] {
      if let id, let t = active.first(where: { $0.id == id }) { return t }
    }
    return active.first
  }
}

/// One exercise as the workout screen shows it.
public struct SessionExercise: Sendable, Equatable, Identifiable {
  public let exercise: TrainExercise
  public let targetSets: Int
  /// This workout's saved sets, as rows (done).
  public let existingRows: [SetRow]
  /// Last time's sets (warm-ups included).
  public let previousSets: [MetricSet]
  public let previousDate: Date?
  public var id: String { exercise.id }

  /// Saved sets show as done; a new workout starts with the planned empty rows.
  public func initialRows() -> [SetRow] {
    existingRows.isEmpty ? (0..<max(1, targetSets)).map { _ in SessionSets.emptyRow() } : existingRows
  }

  /// Last time's working sets, for the placeholders (RIR too).
  public var previousWorking: [LastSet] {
    previousSets.filter { !$0.isWarmup }.map { LastSet(reps: $0.reps, weightKg: $0.weightKg, rir: $0.rir.map { Int($0) }) }
  }

  /// A just-made exercise (no history).
  public static func made(_ e: NewExercise) -> SessionExercise {
    let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let secondary = e.secondary_muscles.map { TrainChecks.cleanMuscles(e.muscle_group, $0) }
    let exercise = TrainExercise(
      id: e.id, name: name, muscleGroup: e.muscle_group, secondary: secondary, equipment: e.equipment,
      isDumbbell: e.is_dumbbell, incrementKg: e.increment_kg, restSeconds: RestTimer.defaultSeconds, note: nil,
      muscles: Muscles.of(
        name: name, muscleGroup: e.muscle_group, secondary: secondary,
        shares: secondary == nil ? nil : e.secondary_shares))
    return SessionExercise(
      exercise: exercise, targetSets: 3, existingRows: [], previousSets: [], previousDate: nil)
  }
}

public struct RecordedWorkout: Sendable, Equatable {
  public let source: String
  public let durationS: Int
  public let avgHr: Int?
  public let maxHr: Int?
  public let activeKcal: Int?

  /// The Watch's lifting kcal is about twice the measured (Apple Health
  /// plan 20a), so its card shows time and heart rate only.
  public var showsKcal: Bool { source != "apple_health" }
}

public struct SessionScreen: Sendable, Equatable {
  public let id: String
  public let templateId: String?
  /// The template's name (Reorder asks whether to change its order too).
  public let templateName: String?
  public let performedAt: Date?
  public let finishedAt: Date?
  public let templateIds: [String]
  /// This workout's exercises, in order.
  public let exerciseIds: [String]
  /// Every exercise, ready to swap in or add.
  public let library: [SessionExercise]
  public let restAfterLastSet: Bool
  /// Settings → Train → Show RIR: off hides the RIR column and ✓ fills none.
  public let showRir: Bool
  public let recorded: RecordedWorkout?
  /// Started on the Watch (WatchGymData.swift); nil for the phone's own.
  public internal(set) var watch: WatchSessionState? = nil

  /// Done asks whether to save it as a template: a workout without one,
  /// started in the last 24 hours (an old imported one doesn't ask).
  public func asksToSaveAsTemplate(now: Date) -> Bool {
    guard templateId == nil, let performedAt else { return false }
    return now.timeIntervalSince(performedAt) < 86_400
  }
}

public struct ExerciseChartPoint: Sendable, Equatable, Identifiable {
  public let date: Date
  public let e1rm: Double?
  public let top: Double?
  public var id: Date { date }
}

public struct ExerciseHistory: Sendable, Equatable {
  public let exercise: TrainExercise
  public let sessions: Int
  public let volume: Comparison
  public let e1rm: Comparison
  public let chart: [ExerciseChartPoint]
  /// No set of it on the phone's full copy: its page offers Delete exercise.
  public let canDelete: Bool
}

/// Train → Recent sessions' third line (2026-11-21): a session's gym window
/// in minutes, and the kcal the calorie goal counted for it (nil when it
/// counted none: no weigh-in yet, under 5 minutes, or no ring data yet).
public struct SessionEnergy: Sendable, Equatable {
  public let minutes: Double
  public let kcal: Double?
}

extension Readouts {
  /// The 12 recent sessions' minutes and counted kcal, by session id. A
  /// readout of its own, so the Train tab's doesn't read months of activity.
  public func sessionEnergy() -> Values<[String: SessionEnergy]> {
    let now = now
    return observeValue { db in try Self.sessionEnergy(db, now: now()) }
  }

  static func sessionEnergy(_ db: Database, now: Date) throws -> [String: SessionEnergy] {
    guard
      let oldest = try String.fetchAll(
        db, sql: "SELECT performed_at FROM workout_sessions ORDER BY julianday(performed_at) DESC LIMIT 12"
      ).last,
      let start = Timestamp.parse(oldest)
    else { return [:] }
    // From the goal's first day (or the oldest session's, if older):
    // the split rule comes from the days read, so the kcal match the goal's
    // while all 12 sessions fall inside the goal's days. An older 12th
    // session widens the days read, and the rule may then differ a little.
    let goalFrom = FoodDay.addDays(FoodDay.dayKey(now), -Energy.historyDays)
    var kcal: [String: Double] = [:]
    for a in try health(db, fromDay: min(FoodDay.foodDayKey(start), goalFrom), now: now).activity {
      for s in a.gym?.sessions ?? [] { if let id = s.id { kcal[id] = s.kcal } }
    }
    var out: [String: SessionEnergy] = [:]
    for s in try gymSessions(db, fromIso: oldest) {
      if let id = s.id { out[id] = SessionEnergy(minutes: s.minutes, kcal: kcal[id]) }
    }
    return out
  }

  /// Read again when the food day turns at 04:00 too, so Hard sets per
  /// muscle moves on while the app stays open.
  public func train() -> Values<TrainHome> {
    let now = now
    return Self.restartingEachFoodDay(now: now) { [self] in
      observeValue { db in try Self.trainHome(db, now: now()) }
    }
  }

  /// `make`'s values, started again each time the food day changes
  /// (checked at least once a minute, so a sleep or a clock change is
  /// caught too).
  static func restartingEachFoodDay<T: Sendable>(
    now: @escaping @Sendable () -> Date, _ make: @escaping @Sendable () -> Values<T>
  ) -> Values<T> {
    AsyncThrowingStream { continuation in
      let task = Task {
        while !Task.isCancelled {
          let day = FoodDay.foodDayKey(now())
          let reader = Task {
            do {
              for try await v in make() { continuation.yield(v) }
            } catch is CancellationError {
            } catch {
              continuation.finish(throwing: error)
            }
          }
          while !Task.isCancelled, FoodDay.foodDayKey(now()) == day {
            let turn = FoodDay.start(of: FoodDay.addDays(day, 1)).timeIntervalSince(now())
            try? await Task.sleep(for: .seconds(min(60, max(1, turn))))
          }
          reader.cancel()
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// Hard sets per muscle alone, for a workout's chart button (2026-11-24):
  /// the month's sets and the exercises, not the whole Gym tab, so each
  /// saved set shows quickly.
  public func hardSets() -> Values<[MuscleHardSets]> {
    let now = now
    return observeValue { db in
      let byId = Dictionary(try Self.exercises(db).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      let today = FoodDay.foodDayKey(now())
      return Muscles.hardSets(try Self.monthSets(db, foodToday: today, known: byId), today: today)
    }
  }

  /// nil once the workout is gone (deleted here or elsewhere).
  public func session(_ id: String) -> Values<SessionScreen?> {
    let now = now
    return observeValue { db in try Self.session(db, id: id, now: now()) }
  }

  public func exercise(_ id: String) -> Values<ExerciseHistory?> {
    let now = now
    return observeValue { db in try Self.exerciseHistory(db, id: id, now: now()) }
  }

  // MARK: - Rows

  static func list(_ text: String?) -> [String]? {
    guard let text, let data = text.data(using: .utf8),
      let any = try? JSONSerialization.jsonObject(with: data) as? [Any]
    else { return nil }
    return any.compactMap { $0 as? String }
  }

  /// A JSON object of muscle → share; nil for null or anything else.
  static func shares(_ text: String?) -> [String: Double]? {
    guard let text, let data = text.data(using: .utf8),
      let any = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return any.compactMapValues { ($0 as? NSNumber)?.doubleValue }
  }

  static func exercise(_ r: Row, prefix: String = "") -> TrainExercise {
    let name: String = r[prefix + "name"]
    let group: String = r[prefix + "muscle_group"]
    let secondary = list(r[prefix + "secondary_muscles"])
    return TrainExercise(
      id: r[prefix + "id"], name: name, muscleGroup: group, secondary: secondary, equipment: r[prefix + "equipment"],
      isDumbbell: r[prefix + "is_dumbbell"], incrementKg: r[prefix + "increment_kg"],
      restSeconds: (r[prefix + "rest_seconds"] as Int?) ?? RestTimer.defaultSeconds, note: r[prefix + "note"],
      muscles: Muscles.of(
        name: name, muscleGroup: group, secondary: secondary, shares: shares(r[prefix + "secondary_shares"])))
  }

  static func exercises(_ db: Database) throws -> [TrainExercise] {
    try Row.fetchAll(db, sql: "SELECT * FROM exercises ORDER BY name").map { exercise($0) }
  }

  /// Every template (oldest first, or only `id`), its exercises by position.
  /// `known`: the exercises already read, so each one's muscles are worked
  /// out once (the name guess is a run of regexes).
  static func templates(_ db: Database, id: String? = nil, known: [String: TrainExercise] = [:]) throws -> [TrainTemplate] {
    let heads = try Row.fetchAll(
      db, sql: "SELECT id, name, archived FROM workout_templates WHERE ? IS NULL OR id = ? ORDER BY created_at, id", arguments: [id, id])
    if heads.isEmpty { return [] }
    var items: [String: [TemplateRow]] = [:]
    for r in try Row.fetchAll(
      db,
      sql: """
        SELECT te.id AS te_id, te.template_id, te.position, te.target_sets, te.rep_low, te.rep_high, e.*
        FROM template_exercises te JOIN exercises e ON e.id = te.exercise_id
        WHERE ? IS NULL OR te.template_id = ? ORDER BY te.position, te.id
        """, arguments: [id, id])
    {
      let rowId: String = r["te_id"]
      items[r["template_id"], default: []].append(
        TemplateRow(
          id: rowId, position: r["position"], targetSets: r["target_sets"], repLow: r["rep_low"], repHigh: r["rep_high"],
          exercise: known[r["id"] as String] ?? exercise(r)))
    }
    return heads.map { t in
      let tid: String = t["id"]
      return TrainTemplate(id: tid, name: t["name"], items: items[tid] ?? [], archived: t["archived"])
    }
  }

  /// One template (nil: the oldest).
  static func template(_ db: Database, id: String? = nil) throws -> TrainTemplate? {
    try templates(db, id: id).first
  }

  static func sinceIso(_ now: Date, days: Double) -> String { isoString(ms: epochMs(now) - days * Stats.dayMs) }

  /// The set's exercise's `Equipment.loadFactor` from a row with its
  /// `equipment` and `name` (1 when the exercise is gone).
  static func loadFactor(_ r: Row) -> Double {
    guard let equipment = r["equipment"] as String?, let name = r["name"] as String? else { return 1 }
    return Equipment.loadFactor(equipment: equipment, name: name)
  }

  static func metricSet(_ r: Row) -> MetricSet {
    MetricSet(
      reps: Double(r["reps"] as Int), weightKg: r["weight_kg"], isWarmup: r["is_warmup"],
      rir: (r["rir"] as Int?).map(Double.init))
  }
}
