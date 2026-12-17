// The Watch app's one shared state (docs/watch-gym-plan.md, "The base fixes
// what the three share"): the screens and the recording only call this
// surface; the files (WatchStore) and the link (PhoneLink) are behind it.
//
// The surface:
// - `snapshot`: what the phone sent (templates, exercises with last time's
//   sets, Show RIR, rest after the last set, the accent). nil: none yet,
//   the screen says "Open the app on your iPhone once".
// - `workout`: the running workout, nil when none. `unsent`: the Watch's
//   finished workouts the phone hasn't taken yet (they count as last time).
// - `start(template:)` (nil: Start empty workout), `addExercise(_:)`,
//   `makeExercise(_:)` (+ New exercise; `madeExercises`, `addChoices`),
//   `addSet(_:)`, `logSet(_:draft:)`, `untick(_:)`, `finish()`,
//   `deleteWorkout(_:)` (a refused one, 11a).
// - Reading a set: `exercise(_:)`, `rows(_:)`, `lastSets(_:)`,
//   `hint(_:)`, `draft(_:)` (what a set's screen opens with),
//   `nextSet(current:)` (what a screen opens with), `nextAfter(_:)` (after
//   Log set or Skip set: forward only), `turned(_:_:steps:)` (the crown).
//   A number turned before Log set lives in the screen's draft only.
// - Rest: `restEndsAt` (nil: no rest), `restExerciseId`,
//   `skipRest()`. Log set starts it unless it was the exercise's
//   last set and Settings doesn't ask.
// - States: `sendState(_:)` per workout id (.sent, .notSent "Not on the
//   iPhone yet", .refused(reason) "The iPhone couldn't save this workout:
//   <reason>"); `saveError` ("Couldn't save on the Watch: try again.",
//   the set stays unlogged), cleared by the next save that works;
//   `keptUnreadable` (7a: a workout in the file couldn't be read, the file
//   kept aside); `recordingNotSaved` (8a), `workoutAutoEnded` (WorkoutRun's to set).
// - Hooks for the recording: `onWorkoutStarted(workout)` after Start;
//   `onWorkoutEnded(workout, end)` after Finish (`.finished`, or `.discarded`
//   when it has no logged set) and after Delete (`.discarded`). A workout
//   ended from the phone calls it too. `recordingFailed` is the recording's
//   to set through `setRecordingFailed(_:)` (logging goes on without it).
// - Made-up data (HEALTH_WATCH_DEMO, `WatchDemo.model`) uses the init and
//   `failSaves`; without it, the Watch's files and the link to the phone.
// - Behind it: every change is written to the Watch's file before it
//   shows, then sent; the phone's snapshot, replies and edits come in
//   through `receiveSnapshot`, `receiveReply` and `receivePhoneCopy`.
import Foundation
import HealthCore
import Observation

enum WorkoutEnd: Sendable, Equatable {
  /// Finish (or the phone's Done) with at least one logged set: the recording is saved.
  case finished
  /// Finish with nothing logged, or deleted: the recording is thrown away.
  case discarded
}

@Observable
final class WatchModel {
  private(set) var snapshot: WatchGymSnapshot?
  private(set) var workout: WatchWorkout?
  private(set) var unsent: [WatchWorkout] = []
  private(set) var restEndsAt: Date?
  private(set) var restExerciseId: String?
  private(set) var saveError: String?
  private(set) var recordingFailed = false
  var recordingNotSaved = false  // Apple Health didn't save the last finished workout; until the next Start
  var workoutAutoEnded = false  // the last workout was left open and ended by itself; until the next Start
  private(set) var keptUnreadable = false
  /// Workout id → its send state; a missing id is .notSent.
  private var sendStates: [String: SendState] = [:]
  /// The latest copy of each workout the phone hasn't confirmed (WatchKept).
  @ObservationIgnored private var pending: [String: WatchWorkout] = [:]

  @ObservationIgnored var onWorkoutStarted: ((WatchWorkout) -> Void)?
  @ObservationIgnored var onWorkoutEnded: ((WatchWorkout, WorkoutEnd) -> Void)?
  /// Made-up only: the next save fails (the save-failed state).
  @ObservationIgnored var failSaves = false
  @ObservationIgnored let now: () -> Date
  /// The Watch's files; nil with made-up data (in memory only, never sent).
  @ObservationIgnored private let store: WatchStore?

  init(
    snapshot: WatchGymSnapshot? = nil, workout: WatchWorkout? = nil, unsent: [WatchWorkout] = [],
    sendStates: [String: SendState] = [:], now: @escaping () -> Date = Date.init, store: WatchStore? = WatchStore.live()
  ) {
    self.snapshot = snapshot ?? store?.loadSnapshot()
    let read = store?.loadKept()
    let kept = read?.kept
    self.keptUnreadable = read?.unreadable ?? false
    self.workout = workout ?? kept?.workout
    self.unsent = unsent.isEmpty ? kept?.unsent ?? [] : unsent
    self.sendStates = sendStates.isEmpty ? kept?.sendStates ?? [:] : sendStates
    self.pending = kept?.pending ?? [:]
    self.now = now
    self.store = store
    if store != nil { PhoneLink.shared.attach(self) }
  }

  static let saveErrorText = "Couldn't save on the Watch: try again."

  // MARK: Reading

  /// The snapshot's, else one made on the Watch the phone hasn't sent back yet.
  func exercise(_ id: String) -> WatchExercise? {
    snapshot?.exercise(id) ?? madeExercises.first { $0.id == id }?.asExercise
  }

  /// Exercises made on the Watch that no snapshot holds yet (`WatchGym.madeExercises`).
  var madeExercises: [WatchNewExercise] {
    WatchGym.madeExercises((workout.map { [$0] } ?? []) + unsent + Array(pending.values), snapshot: snapshot)
  }

  /// + Add exercise's list: every exercise not in the workout, made ones included.
  var addChoices: [WatchExercise] {
    WatchGym.addChoices(snapshot: snapshot, made: madeExercises, inWorkout: workout?.exerciseIds ?? [])
  }
  func rows(_ exerciseId: String) -> [SetRow] { workout?.rows(exerciseId) ?? [] }
  var showRir: Bool { snapshot?.showRir ?? false }

  func sendState(_ workoutId: String) -> SendState { sendStates[workoutId] ?? .notSent }

  /// The Start screen's refused and not-sent workouts (`WatchGym.startLists`).
  var startLists: (refused: [WatchWorkout], notSent: [WatchWorkout]) { WatchGym.startLists(unsent, states: sendStates) }

  /// Last time's working sets, the Watch's unsent workouts counted.
  func lastSets(_ exerciseId: String) -> [LastSet] {
    guard let ex = exercise(exerciseId) else { return [] }
    return WatchGym.lastSets(ex, unsent: unsent, before: workout?.startedAt ?? now())
  }

  /// The set's starting numbers: the phone's grey ones (`WatchGym.lastFor`).
  func hint(_ place: SetPlace) -> SetHint? {
    WatchGym.lastFor(rows(place.exerciseId), index: place.index, last: lastSets(place.exerciseId))
  }

  func draft(_ place: SetPlace) -> SetDraft {
    let rows = rows(place.exerciseId)
    guard rows.indices.contains(place.index) else { return SetDraft() }
    return WatchGym.draft(rows[place.index], hint: hint(place), showRir: showRir)
  }

  func nextSet(current: String?) -> SetPlace? { workout.flatMap { WatchGym.nextSet($0, current: current) } }

  /// Where the screen goes after Log set or Skip set at `place`; nil: the workout's list.
  func nextAfter(_ place: SetPlace) -> SetPlace? { workout.flatMap { WatchGym.nextAfter($0, place) } }

  func turned(_ draft: SetDraft, _ field: WatchGym.Field, steps: Int) -> SetDraft {
    WatchGym.turned(draft, field, steps: steps)
  }

  // MARK: Changing

  func start(template: WatchTemplate?) {
    guard let snapshot, workout == nil else { return }
    let w = WatchGym.start(id: UUID().uuidString.lowercased(), template: template, snapshot: snapshot, at: now())
    guard save(w) else { return }
    onWorkoutStarted?(w)
  }

  func addExercise(_ exerciseId: String) {
    guard let w = workout else { return }
    save(WatchGym.add(w, exerciseId, made: madeExercises, at: now()))
  }

  /// + New exercise's Add: made and added to the workout. false: not valid,
  /// or the save failed (`saveError`).
  @discardableResult
  func makeExercise(_ e: WatchNewExercise) -> Bool {
    guard let w = workout, e.isValid else { return false }
    return save(WatchGym.makeExercise(w, e, at: now()))
  }

  func addSet(_ exerciseId: String) {
    guard let w = workout else { return }
    save(WatchGym.addSet(w, exerciseId, at: now()))
  }

  /// Log set. false: nothing to log, or the save failed (`saveError`).
  @discardableResult
  func logSet(_ place: SetPlace, draft: SetDraft) -> Bool {
    guard let w = workout, let snapshot else { return false }
    let rowsBefore = w.rows(place.exerciseId)
    guard
      let next = WatchGym.logSet(w, place, draft: draft, hint: hint(place), showRir: snapshot.showRir, at: now()),
      save(next)
    else { return false }
    if WatchGym.restsAfterLog(rowsBefore, index: place.index, restAfterLastSet: snapshot.restAfterLastSet) {
      let seconds = exercise(place.exerciseId)?.restSeconds ?? RestTimer.defaultSeconds
      restEndsAt = now().addingTimeInterval(TimeInterval(seconds))
      restExerciseId = place.exerciseId
    } else {
      skipRest()
    }
    return true
  }

  /// Un-tick: the row empties; its numbers come back as the screen's draft.
  func untick(_ place: SetPlace) -> SetDraft? {
    guard let w = workout, let (next, draft) = WatchGym.untick(w, place, at: now()), save(next) else { return nil }
    return draft
  }

  func skipRest() {
    restEndsAt = nil
    restExerciseId = nil
  }

  func finish(at: Date? = nil, quiet: Bool = false) {  // a workout left open: Done at its last change, no red line
    guard let w = workout else { return }
    let done = WatchGym.finish(w, at: at ?? now())
    let logged = done.sets.contains { $0.row.done }
    // Sent even with nothing logged: the phone then removes its empty copy.
    guard
      commit(quiet: quiet, { k in
        k.workout = nil
        if logged { k.unsent.append(done) }
        k.pending[done.id] = done
        if k.sendStates[done.id] == nil { k.sendStates[done.id] = .notSent }
      })
    else { return }
    send(done)
    skipRest()
    onWorkoutEnded?(done, logged ? .finished : .discarded)
  }

  /// Delete workout: a refused one kept on the Watch (11a), or the running
  /// one. Final on the phone too: the deleted copy is sent.
  func deleteWorkout(_ id: String) {
    let running = workout.flatMap { $0.id == id ? $0 : nil }
    guard let copy = running ?? unsent.first(where: { $0.id == id }) ?? pending[id] else { return }
    var deleted = copy
    deleted.deleted = true
    guard
      commit({ k in
        if k.workout?.id == id { k.workout = nil }
        k.unsent.removeAll { $0.id == id }
        k.sendStates[id] = nil
        k.pending[id] = deleted
      })
    else { return }
    send(deleted)
    if let running {
      skipRest()
      onWorkoutEnded?(running, .discarded)
    }
  }

  func setRecordingFailed(_ failed: Bool) { recordingFailed = failed }

  /// Every change to the running workout goes through here: written to the
  /// Watch's file before it shows, then sent.
  @discardableResult
  private func save(_ w: WatchWorkout) -> Bool {
    guard
      commit({ k in
        k.workout = w
        k.pending[w.id] = w
        if k.sendStates[w.id] == nil { k.sendStates[w.id] = .notSent }
      })
    else { return false }
    send(w)
    return true
  }

  // MARK: - Kept and sent (WatchStore, PhoneLink)

  private var kept: WatchKept { WatchKept(workout: workout, unsent: unsent, pending: pending, sendStates: sendStates) }

  /// The change written to the file first; only then shown. A failed write
  /// shows `saveError` and changes nothing.
  @discardableResult
  private func commit(quiet: Bool = false, _ change: (inout WatchKept) -> Void) -> Bool {
    var next = kept
    change(&next)
    do {
      if failSaves { throw CocoaError(.fileWriteUnknown) }
      try store?.save(next)
    } catch {
      if !quiet { saveError = Self.saveErrorText }
      return false
    }
    if !quiet { saveError = nil }
    workout = next.workout
    unsent = next.unsent
    pending = next.pending
    sendStates = next.sendStates
    return true
  }

  private func send(_ w: WatchWorkout) {
    if store != nil { PhoneLink.shared.send(w) }
  }

  /// The phone came into reach, or a snapshot arrived: every copy it hasn't
  /// confirmed, again.
  func resend() {
    for w in pending.values { send(w) }
    // Still waiting for the phone's snapshot: ask for it.
    if snapshot == nil, store != nil { PhoneLink.shared.askForSnapshot() }
  }

  /// The phone's snapshot (its application context).
  func receiveSnapshot(_ data: Data) {
    guard let s = try? WatchLinkPayload.decode(WatchGymSnapshot.self, data) else { return }
    // A failed write keeps it for this run; the system delivers it again at the next start.
    try? store?.save(s)
    snapshot = s
    // Workouts the phone took now count from the snapshot.
    commit(quiet: true) { k in k.unsent.removeAll { k.sendStates[$0.id] == .sent && k.pending[$0.id] == nil } }
    resend()
  }

  /// Delete all ran on the phone at `erasedAt` (its context or an erased
  /// refusal, whichever comes first): the snapshot made and the workouts
  /// begun before it go, with no red row; one running ends, back to Start
  /// (8a). A failed write or removal is retried when the system delivers
  /// the context again at the next start; a repeat finds nothing left.
  func receiveErased(_ erasedAt: Date) {
    let ids = WatchGym.erasedIds((workout.map { [$0] } ?? []) + unsent + Array(pending.values), erasedAt: erasedAt)
    let running = workout.flatMap { ids.contains($0.id) ? $0 : nil }
    if !ids.isEmpty {
      guard
        commit(quiet: true, { k in
          if let w = k.workout, ids.contains(w.id) { k.workout = nil }
          k.unsent.removeAll { ids.contains($0.id) }
          for id in ids { (k.pending[id], k.sendStates[id]) = (nil, nil) }
        })
      else { return }
      if store != nil { PhoneLink.shared.cancel(ids) }
    }
    if let s = snapshot, WatchGym.erased(s.madeAt, erasedAt: erasedAt) {
      try? store?.removeSnapshot()
      snapshot = nil
    }
    if let running {
      skipRest()
      onWorkoutEnded?(running, .discarded)
    }
  }

  /// The phone's answer to a copy sent.
  func receiveReply(_ data: Data) {
    guard let r = try? WatchLinkPayload.decode(WatchReply.self, data) else { return }
    // Erased by Delete all: cleared, never a red row (before the check
    // below, so a late answer still clears).
    if let erasedAt = r.erased { return receiveErased(erasedAt) }
    // A late answer to an older copy (its message failed and it went by the
    // queue after a newer copy was applied) must not mark a confirmed workout
    // unsent: nothing would send it again.
    if r.result == .refused || r.result == .notReady, pending[r.workoutId] == nil { return }
    switch r.result {
    case .refused:
      commit(quiet: true) { $0.sendStates[r.workoutId] = .refused(r.reason ?? "") }
    case .notReady:
      commit(quiet: true) { $0.sendStates[r.workoutId] = .notSent }
    case .applied, .merged:
      if let copy = r.workout { take(copy) }
    }
  }

  /// A phone edit to a Watch workout (or Done or Delete made there).
  func receivePhoneCopy(_ data: Data) {
    guard let copy = try? WatchLinkPayload.decode(WatchWorkout.self, data) else { return }
    take(copy)
  }

  /// The phone's copy merged into the Watch's (`WatchGym.takePhoneCopy`).
  /// Sent: only when the phone's copy already holds everything; the Watch's
  /// own newer changes were queued when they were made. A copy of a workout
  /// the Watch no longer holds is left alone.
  private func take(_ phone: WatchWorkout) {
    let id = phone.id
    let running = workout?.id == id ? workout : nil
    guard let mine = running ?? unsent.first(where: { $0.id == id }) ?? pending[id] else { return }
    let (merged, phoneHasAll) = WatchGym.takePhoneCopy(mine: mine, phone: phone)
    let logged = merged.sets.contains { $0.row.done }
    let ended = running != nil && (merged.deleted || merged.isDone)
    guard
      commit(
        quiet: true,
        { k in
          if merged.deleted {
            if k.workout?.id == id { k.workout = nil }
            k.unsent.removeAll { $0.id == id }
            k.sendStates[id] = nil
            k.pending[id] = phoneHasAll ? nil : merged
            return
          }
          if k.workout?.id == id { k.workout = merged.isDone ? nil : merged }
          if let i = k.unsent.firstIndex(where: { $0.id == id }) {
            k.unsent[i] = merged
          } else if ended && logged {
            k.unsent.append(merged)
          }
          k.pending[id] = phoneHasAll ? nil : merged
          k.sendStates[id] = phoneHasAll ? .sent : .notSent
          // An empty Done the phone has removed: nothing left to show.
          if phoneHasAll && k.workout?.id != id && !k.unsent.contains(where: { $0.id == id }) { k.sendStates[id] = nil }
        })
    else { return }
    if ended, let running {
      skipRest()
      onWorkoutEnded?(merged.deleted ? running : merged, logged && !merged.deleted ? .finished : .discarded)
    }
  }
}
