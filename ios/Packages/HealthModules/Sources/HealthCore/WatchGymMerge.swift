// A Watch workout's edits, each stamping its change time, and the merge of
// two copies (docs/watch-gym-plan.md step 1, answer 13a): per set id the
// later change, a removal against an edit by their times, a tie keeps the
// receiver's; the exercise list and Done the same way; an exercise with
// sets never dropped from the list. Types in WatchGym.swift.
import Foundation

extension WatchGym {
  /// A new workout: a template's exercises (those the snapshot knows) with
  /// their planned empty rows, or empty (4b).
  public static func start(id: String, template: WatchTemplate?, snapshot: WatchGymSnapshot, at: Date) -> WatchWorkout {
    let known = Set(snapshot.exercises.map(\.id))
    var ids: [String] = []
    var sets: [WatchSet] = []
    for r in template?.rows ?? [] where known.contains(r.exerciseId) && !ids.contains(r.exerciseId) {
      ids.append(r.exerciseId)
      sets += (0..<max(1, r.targetSets)).map { _ in WatchSet(exerciseId: r.exerciseId, row: SessionSets.emptyRow(), changedAt: at) }
    }
    return WatchWorkout(id: id, templateId: template?.id, startedAt: at, exerciseIds: ids, exercisesChangedAt: at, sets: sets)
  }

  /// + Add exercise (14a): at the end, once, with 3 empty rows.
  public static func addExercise(_ w: WatchWorkout, _ exerciseId: String, at: Date) -> WatchWorkout {
    if w.exerciseIds.contains(exerciseId) { return w }
    var n = w
    n.exerciseIds.append(exerciseId)
    n.exercisesChangedAt = at
    n.sets += (0..<addedExerciseSets).map { _ in WatchSet(exerciseId: exerciseId, row: SessionSets.emptyRow(), changedAt: at) }
    return n
  }

  /// + Set: an empty row at the end of the exercise.
  public static func addSet(_ w: WatchWorkout, _ exerciseId: String, at: Date) -> WatchWorkout {
    var n = w
    let row = WatchSet(exerciseId: exerciseId, row: SessionSets.emptyRow(), changedAt: at)
    if let lastIndex = n.sets.lastIndex(where: { $0.exerciseId == exerciseId }) {
      n.sets.insert(row, at: lastIndex + 1)
    } else {
      n.sets.append(row)
    }
    return n
  }

  /// Log set: the draft written to the row through `SessionSets.toggleDone`
  /// (last time's RIR, else 2, when the draft has none and Show RIR is on).
  /// nil when the set is already done, missing, or would stay empty.
  public static func logSet(
    _ w: WatchWorkout, _ place: SetPlace, draft: SetDraft, hint: SetHint?, showRir: Bool, at: Date
  ) -> WatchWorkout? {
    guard let i = setIndex(w, place), !w.sets[i].row.done else { return nil }
    var row = w.sets[i].row
    if let kg = draft.kg { row.setKg(kg) }
    if let reps = draft.reps { row.reps = String(reps) }
    row.rir = showRir && !row.isWarmup ? (draft.rir.map(String.init) ?? "") : ""
    // A row with no numbers would show as logged here and be dropped by the phone (`canLog`).
    guard let logged = SessionSets.toggleDone(row, hint: hint, at: Timestamp.iso(at), withRir: showRir), hasNumbers(logged)
    else { return nil }
    var n = w
    n.sets[i].row = logged
    n.sets[i].changedAt = at
    return n
  }

  /// Un-tick: the row goes back to empty (an unlogged row carries no
  /// numbers, or the phone would save it and reopen it as done); its
  /// numbers come back as the screen's draft.
  public static func untick(_ w: WatchWorkout, _ place: SetPlace, at: Date) -> (workout: WatchWorkout, draft: SetDraft)? {
    guard let i = setIndex(w, place), w.sets[i].row.done else { return nil }
    let old = w.sets[i].row
    var n = w
    n.sets[i].row = SetRow(isWarmup: old.isWarmup, id: old.id)
    n.sets[i].changedAt = at
    let draft = SetDraft(
      kg: old.kg, reps: SessionSets.parseInt(old.reps),
      rir: old.rir.isEmpty ? nil : SessionSets.parseInt(old.rir))
    return (n, draft)
  }

  /// Done.
  public static func finish(_ w: WatchWorkout, at: Date) -> WatchWorkout {
    var n = w
    n.finishedAt = at
    n.doneChangedAt = at
    return n
  }

  /// A row `toSetInputs` would save (reps or kg above 0).
  static func hasNumbers(_ row: SetRow) -> Bool { lastSet(row) != nil }

  static func setIndex(_ w: WatchWorkout, _ place: SetPlace) -> Int? {
    let indices = w.sets.indices.filter { w.sets[$0].exerciseId == place.exerciseId }
    return indices.indices.contains(place.index) ? indices[place.index] : nil
  }

  /// One side's knowledge of a set: there (with its change time), removed
  /// (with the removal's), or never seen.
  enum Known {
    case present(WatchSet)
    case removed(Date)
    case unseen

    var time: Date? {
      switch self {
      case .present(let s): return s.changedAt
      case .removed(let at): return at
      case .unseen: return nil
      }
    }
  }

  /// `mine` (the receiver's copy) merged with `theirs`.
  public static func merge(_ mine: WatchWorkout, _ theirs: WatchWorkout) -> WatchWorkout {
    let mineById = Dictionary(mine.sets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let theirsById = Dictionary(theirs.sets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    func known(_ byId: [String: WatchSet], _ removed: [String: Date], _ id: String) -> Known {
      if let s = byId[id] { return .present(s) }
      if let at = removed[id] { return .removed(at) }
      return .unseen
    }

    var out = mine
    var sets: [WatchSet] = []
    var removed: [String: Date] = [:]
    var seen = Set<String>()
    for id in mine.sets.map(\.id) + theirs.sets.map(\.id) + Array(mine.removed.keys) + Array(theirs.removed.keys)
    where seen.insert(id).inserted {
      let m = known(mineById, mine.removed, id)
      let t = known(theirsById, theirs.removed, id)
      // The later change wins; a tie (or theirs never seen) keeps mine.
      let winner: Known
      switch (m.time, t.time) {
      case (nil, _): winner = t
      case (_, nil): winner = m
      case (let mt?, let tt?): winner = tt > mt ? t : m
      }
      switch winner {
      case .present(let s): sets.append(s)
      case .removed(let at): removed[id] = at
      case .unseen: break
      }
    }
    // Sets keep mine's order, theirs' new ones after (within each exercise).
    out.sets = sets
    out.removed = removed

    if theirs.exercisesChangedAt > mine.exercisesChangedAt {
      out.exerciseIds = theirs.exerciseIds
      out.exercisesChangedAt = theirs.exercisesChangedAt
    }
    // An exercise with a set that has numbers is never dropped. Empty planned
    // rows don't count: the phone never saves them, so they would bring back
    // an exercise the phone removed later.
    out.sets = sets.filter { out.exerciseIds.contains($0.exerciseId) || hasNumbers($0.row) }
    for s in out.sets where !out.exerciseIds.contains(s.exerciseId) { out.exerciseIds.append(s.exerciseId) }

    if let tt = theirs.doneChangedAt, mine.doneChangedAt.map({ tt > $0 }) ?? true {
      out.finishedAt = theirs.finishedAt
      out.doneChangedAt = tt
    }
    out.deleted = mine.deleted || theirs.deleted
    out.newExercises = mergedNew(mine.newExercises, theirs.newExercises)
    return out
  }
}
