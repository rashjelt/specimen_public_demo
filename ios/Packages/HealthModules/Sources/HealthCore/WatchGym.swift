// The Watch's gym workouts (docs/watch-gym-plan.md step 1): what the phone
// sends the Watch (the snapshot), a workout as both keep it, and the rules
// both sides share: the crown's steps, the next set, last time's numbers
// with the Watch's unsent workouts counted, and "last change wins" per set,
// for the exercise list and for Done (answers 3b, 13a).
// Change times are compared with `<`/`>` only (ios/CLAUDE.md: never `<=`
// between two Dates).
import Foundation

/// One exercise as the Watch knows it, with last time's working sets.
public struct WatchExercise: Sendable, Equatable, Codable, Identifiable {
  public let id: String
  public let name: String
  public let isDumbbell: Bool
  /// The exercise's own weight step; 0 or less: none (the crown then steps 0,5 kg).
  public let incrementKg: Double
  public let restSeconds: Int
  /// Last time's working sets (warm-ups left out), in order; empty before any.
  public let lastSets: [LastSet]
  /// When last time was (its workout's start); nil before any.
  public let lastAt: Date?

  public init(
    id: String, name: String, isDumbbell: Bool, incrementKg: Double, restSeconds: Int, lastSets: [LastSet], lastAt: Date?
  ) {
    self.id = id
    self.name = name
    self.isDumbbell = isDumbbell
    self.incrementKg = incrementKg
    self.restSeconds = restSeconds
    self.lastSets = lastSets
    self.lastAt = lastAt
  }
}

public struct WatchTemplateRow: Sendable, Equatable, Codable {
  public let exerciseId: String
  public let targetSets: Int
  public init(exerciseId: String, targetSets: Int) {
    self.exerciseId = exerciseId
    self.targetSets = targetSets
  }
}

public struct WatchTemplate: Sendable, Equatable, Codable, Identifiable {
  public let id: String
  public let name: String
  public let rows: [WatchTemplateRow]
  /// The newest workout started from it; nil: never used. Optional, so a
  /// snapshot from a phone before this field decodes as "never used".
  public let lastUsedAt: Date?
  public init(id: String, name: String, rows: [WatchTemplateRow], lastUsedAt: Date? = nil) {
    self.id = id
    self.name = name
    self.rows = rows
    self.lastUsedAt = lastUsedAt
  }
}

/// What the phone sends the Watch: enough to train with the phone at home (1a).
public struct WatchGymSnapshot: Sendable, Equatable, Codable {
  /// Templates not archived, the last used first.
  public let templates: [WatchTemplate]
  /// Every exercise, in the phone picker's order (+ Add exercise's list).
  public let exercises: [WatchExercise]
  public let showRir: Bool
  public let restAfterLastSet: Bool
  /// The phone's accent, "#rrggbb".
  public let accent: String
  public let madeAt: Date

  public init(
    templates: [WatchTemplate], exercises: [WatchExercise], showRir: Bool, restAfterLastSet: Bool, accent: String, madeAt: Date
  ) {
    self.templates = templates
    self.exercises = exercises
    self.showRir = showRir
    self.restAfterLastSet = restAfterLastSet
    self.accent = accent
    self.madeAt = madeAt
  }

  public func exercise(_ id: String) -> WatchExercise? { exercises.first { $0.id == id } }
}

/// One set of a Watch workout, with the time of its last change.
public struct WatchSet: Sendable, Equatable, Codable, Identifiable {
  public var exerciseId: String
  public var row: SetRow
  public var changedAt: Date
  public var id: String { row.id }

  public init(exerciseId: String, row: SetRow, changedAt: Date) {
    self.exerciseId = exerciseId
    self.row = row
    self.changedAt = changedAt
  }
}

/// A workout as the Watch and the phone both keep it (3b: editable on both).
public struct WatchWorkout: Sendable, Equatable, Codable, Identifiable {
  /// The session id, made on the Watch.
  public let id: String
  public let templateId: String?
  public let startedAt: Date
  public var exerciseIds: [String]
  public var exercisesChangedAt: Date
  /// Every set, in order within its exercise.
  public var sets: [WatchSet]
  /// Removed set id → when it was removed.
  public var removed: [String: Date]
  public var finishedAt: Date?
  /// When Done (or its undoing) last changed; nil: never.
  public var doneChangedAt: Date?
  /// Deleted on either side (a refused workout deleted on the Watch, 11a).
  public var deleted: Bool
  /// Exercises made on the Watch for this workout (`WatchGymNewExercise.swift`);
  /// optional, so the Watch's files from before decode. The phone's own copy
  /// never carries them.
  public var newExercises: [WatchNewExercise]?

  public init(
    id: String, templateId: String?, startedAt: Date, exerciseIds: [String], exercisesChangedAt: Date, sets: [WatchSet] = [],
    removed: [String: Date] = [:], finishedAt: Date? = nil, doneChangedAt: Date? = nil, deleted: Bool = false,
    newExercises: [WatchNewExercise]? = nil
  ) {
    self.newExercises = newExercises
    self.id = id
    self.templateId = templateId
    self.startedAt = startedAt
    self.exerciseIds = exerciseIds
    self.exercisesChangedAt = exercisesChangedAt
    self.sets = sets
    self.removed = removed
    self.finishedAt = finishedAt
    self.doneChangedAt = doneChangedAt
    self.deleted = deleted
  }

  public var isDone: Bool { finishedAt != nil }

  public func rows(_ exerciseId: String) -> [SetRow] { sets.filter { $0.exerciseId == exerciseId }.map(\.row) }

  /// The rows as `SessionSets.toSetInputs` takes them.
  public var rowsByEx: [String: [SetRow]] { Dictionary(grouping: sets, by: \.exerciseId).mapValues { $0.map(\.row) } }
}

/// A number turned before Log set (the screen's draft, never the row's).
public struct SetDraft: Sendable, Equatable, Codable {
  public var kg: Double?
  public var reps: Int?
  public var rir: Int?
  public init(kg: Double? = nil, reps: Int? = nil, rir: Int? = nil) {
    self.kg = kg
    self.reps = reps
    self.rir = rir
  }
}

/// Where the next set is: the exercise and the set's index in its rows.
public struct SetPlace: Sendable, Equatable, Codable {
  public let exerciseId: String
  public let index: Int
  public init(exerciseId: String, index: Int) {
    self.exerciseId = exerciseId
    self.index = index
  }
}

public enum WatchGym {
  public enum Field: String, Sendable, Codable, CaseIterable { case kg, reps, rir }

  /// The crown's kg step on every exercise (the user's 2026-11-25, replacing
  /// 5a's per-exercise step; the snapshot's `incrementKg` goes unused here).
  public static let kgStep = 0.5
  public static let rirRange = 0...5
  /// The range checks of `saveSessionSets`, so the crown never makes a
  /// number the phone refuses.
  public static let maxKg = SessionSets.maxKg
  public static let maxReps = SessionSets.repsRange.upperBound
  /// Planned sets for an exercise added off the template (as the phone's 3).
  public static let addedExerciseSets = 3

  /// The template Start labels "last used": the one with the newest
  /// workout; nil when none has been used, so a never-used first template
  /// gets no label.
  public static func lastUsedId(_ templates: [WatchTemplate]) -> String? {
    var best: WatchTemplate? = nil
    for t in templates {
      guard let at = t.lastUsedAt else { continue }
      if let b = best?.lastUsedAt, !(at > b) { continue }
      best = t
    }
    return best?.id
  }

  /// One crown step: kg by 0,5, reps and RIR by 1.
  public static func crownStep(_ field: Field) -> Double {
    switch field {
    case .kg: return kgStep
    case .reps, .rir: return 1
    }
  }

  /// The draft after `steps` crown steps (negative: down), kept in range;
  /// an empty kg or reps starts from 0, an empty RIR from 2.
  public static func turned(_ draft: SetDraft, _ field: Field, steps: Int) -> SetDraft {
    var d = draft
    let by = crownStep(field) * Double(steps)
    switch field {
    case .kg: d.kg = min(maxKg, max(0, jsRound(((d.kg ?? 0) + by) * 100) / 100))
    case .reps: d.reps = min(maxReps, max(0, (d.reps ?? 0) + Int(by)))
    case .rir: d.rir = min(rirRange.upperBound, max(rirRange.lowerBound, (d.rir ?? SessionSets.defaultRir) + Int(by)))
    }
    return d
  }

  /// Last time's working sets for an exercise: the snapshot's, unless one of
  /// the Watch's workouts the phone hasn't taken yet is newer and logged it.
  /// `before`: the running workout's start (it never counts as its own last time).
  public static func lastSets(_ exercise: WatchExercise, unsent: [WatchWorkout], before: Date) -> [LastSet] {
    var best: (at: Date, sets: [LastSet])? = nil
    for w in unsent where !w.deleted && w.startedAt < before {
      let done = w.sets.filter { $0.exerciseId == exercise.id && $0.row.done && !$0.row.isWarmup }
      let sets = done.compactMap { lastSet($0.row) }
      if sets.isEmpty { continue }
      if let b = best, !(w.startedAt > b.at) { continue }
      best = (w.startedAt, sets)
    }
    if let best, exercise.lastAt.map({ best.at > $0 }) ?? true { return best.sets }
    return exercise.lastSets
  }

  static func lastSet(_ row: SetRow) -> LastSet? {
    let reps = SessionSets.parseInt(row.reps) ?? 0
    let kg = row.kg ?? 0
    if reps <= 0 && kg <= 0 { return nil }
    return LastSet(reps: Double(max(0, reps)), weightKg: max(0, kg), rir: row.rir.isEmpty ? nil : SessionSets.parseInt(row.rir))
  }

  /// Set `index`'s starting numbers, the phone's grey ones (`SessionSets.hint`,
  /// 2026-11-26): last time's for a set it had, else the set above's.
  public static func lastFor(_ rows: [SetRow], index: Int, last: [LastSet]) -> SetHint? {
    SessionSets.hint(rows, index, last: last)
  }

  /// The draft a set's screen opens with: the row's own numbers, else its
  /// grey ones (`lastFor`); RIR only with Show RIR on.
  public static func draft(_ row: SetRow, hint: SetHint?, showRir: Bool) -> SetDraft {
    let filled = SessionSets.fill(row, hint)
    let rir: Int? =
      showRir && !row.isWarmup ? (row.rir.isEmpty ? hint?.rir ?? SessionSets.defaultRir : SessionSets.parseInt(row.rir)) : nil
    return SetDraft(kg: filled.kg, reps: SessionSets.parseInt(filled.reps), rir: rir)
  }

  /// The set a screen opens with (Start, a list tap, a page swiped to): the
  /// first not done in `current`, else the first not done in list order;
  /// nil when every set is done. After Log set or Skip set: `nextAfter`.
  public static func nextSet(_ w: WatchWorkout, current: String?) -> SetPlace? {
    let order = (current.map { [$0] } ?? []) + w.exerciseIds
    for ex in order {
      if let i = w.rows(ex).firstIndex(where: { !$0.done }) { return SetPlace(exerciseId: ex, index: i) }
    }
    return nil
  }

  /// Where the screen goes from a set just logged or skipped (the user's
  /// 2026-11-28): forward only. The first open set later in the same
  /// exercise; else, down the list from the next exercise, the first
  /// exercise with an open set, at its first open one; nil (the workout's
  /// list) when there is none. Never an earlier exercise or an earlier set:
  /// those stay open to go back to by hand.
  public static func nextAfter(_ w: WatchWorkout, _ place: SetPlace) -> SetPlace? {
    if let i = laterOpen(w.rows(place.exerciseId), after: place.index) {
      return SetPlace(exerciseId: place.exerciseId, index: i)
    }
    guard let at = w.exerciseIds.firstIndex(of: place.exerciseId) else { return nil }
    for ex in w.exerciseIds[(at + 1)...] {
      if let i = w.rows(ex).firstIndex(where: { !$0.done }) { return SetPlace(exerciseId: ex, index: i) }
    }
    return nil
  }

  static func laterOpen(_ rows: [SetRow], after index: Int) -> Int? {
    rows.indices.first { $0 > index && !rows[$0].done }
  }

  /// Whether rest runs after logging set `index` (rows before the log): not
  /// after the exercise's last set unless Settings asks. The last set is
  /// the one `nextAfter` leaves the exercise from: no open set after it,
  /// whatever is open before it (the user's 2026-11-28).
  public static func restsAfterLog(_ rows: [SetRow], index: Int, restAfterLastSet: Bool) -> Bool {
    restAfterLastSet || laterOpen(rows, after: index) != nil
  }

  /// Log set needs kg or reps above 0: a set of 0 kg × 0 reps would be
  /// ticked on the Watch and dropped by the phone (`toSetInputs`).
  public static func canLog(_ draft: SetDraft) -> Bool { (draft.kg ?? 0) > 0 || (draft.reps ?? 0) > 0 }

  /// The crown's free reading (`digitalCrownRotation` at `.low`, no `by:`)
  /// per step. 30 % fewer steps per turn than 0,238 (the user's
  /// 2026-11-28): 0,238 / 0,7 = 0,340. Measured on the Simulator, one turn
  /// moves the free reading by 3,57: 15 steps at 0,238, 10 now.
  public static let crownDetent = 0.34

  /// Whole steps between the reading at the last step and the reading now:
  /// one per `detent` turned since that step, towards 0, so a reading
  /// resting at a step never flickers between two numbers. The caller moves
  /// its last-step reading on by `steps * detent`.
  public static func crownSteps(from lastStep: Double, to now: Double, detent: Double = crownDetent) -> Int {
    // A thousandth of a step: fractions don't add up exactly in binary.
    let turned = (now - lastStep) / detent
    return Int((turned + (turned < 0 ? -0.001 : 0.001)).rounded(.towardZero))
  }

  /// How late after rest's end the rest screen may still tap: within it the
  /// screen was in front as the time ran out. A screen that wakes later (the
  /// wrist raised after rest ended) stays quiet, since the recording's tap
  /// (`WorkoutRun`) already came with the wrist down.
  public static let restTapWindow: TimeInterval = 2

  /// The rest screen taps at `now`, its countdown having just reached 0.
  public static func restScreenTaps(end: Date, now: Date) -> Bool {
    now.timeIntervalSince(end) < restTapWindow
  }
}
