// What the phone and the Watch send each other over WatchConnectivity
// (docs/watch-gym-plan.md step 2) and the rules both sides apply to it:
// whether two copies of a workout hold the same, what the Watch keeps after
// the phone's copy, and which rows the phone's open workout screen takes in
// after a Watch change. The payloads are JSON in a property list (Data
// under one key), so both ends decode the same Codable types.
import Foundation

/// The phone's answer to a workout the Watch sent.
public struct WatchReply: Sendable, Equatable, Codable {
  public enum Result: String, Sendable, Codable {
    /// Saved as sent.
    case applied
    /// Saved, merged with the phone's edits: `workout` is the phone's copy.
    case merged
    /// A value the phone refuses (`reason`); nothing saved (11a).
    case refused
    /// The phone can't take it now (the first screen, the demo open, a
    /// change that failed); the Watch sends it again later.
    case notReady
  }

  public let workoutId: String
  public let result: Result
  public let reason: String?
  /// The phone's copy after saving (applied and merged).
  public let workout: WatchWorkout?
  /// Refused because Delete all erased it: the phone's `erasedAt`. The
  /// Watch clears it with no red row (`WatchGym.erased`).
  public let erased: Date?

  public init(workoutId: String, result: Result, reason: String? = nil, workout: WatchWorkout? = nil, erased: Date? = nil) {
    self.workoutId = workoutId
    self.result = result
    self.reason = reason
    self.workout = workout
    self.erased = erased
  }

  /// The refusal's reason when the phone can't decode a workout the Watch
  /// sent (a Watch app newer than the phone's; answer 9a of
  /// docs/audit-save-failures-plan.md). The Watch keeps it and sends it again.
  public static let phoneTooOld = "the iPhone app is older than the Watch app, update it."
}

/// Where a Watch workout stands with the phone, as the Watch keeps it.
public enum SendState: Sendable, Equatable, Codable {
  case sent
  /// "Not on the iPhone yet".
  case notSent
  /// "The iPhone couldn't save this workout: <reason>" (11a).
  case refused(String)

  public var isRefused: Bool {
    if case .refused = self { return true }
    return false
  }
}

/// Settings → Devices → Watch app: what the phone can tell about the Watch
/// app. Never "Connected": the phone can't know the Watch got the snapshot.
public enum WatchAppStatus: Sendable, Equatable {
  case installed
  case notInstalled
  case notPaired
  /// The demo never sends to the Watch.
  case demo

  public var text: String {
    switch self {
    case .installed: "Installed"
    case .notInstalled: "Not installed"
    case .notPaired: "No Watch paired"
    case .demo: "Not used in the demo"
    }
  }

  /// nil until WatchConnectivity has activated: paired and installed read
  /// false before then, which would show "No Watch paired" for a moment.
  public static func pick(demo: Bool, supported: Bool, activated: Bool, paired: Bool, installed: Bool) -> WatchAppStatus? {
    if demo { return .demo }
    if !supported { return .notPaired }
    if !activated { return nil }
    if !paired { return .notPaired }
    return installed ? .installed : .notInstalled
  }
}

/// The keys of the property lists sent, each holding JSON `Data`.
public enum WatchLinkPayload {
  /// `updateApplicationContext`: the latest `WatchGymSnapshot`.
  public static let snapshot = "snapshot"
  /// In every application context once Delete all has run: when it ran, as
  /// Double seconds since 1970 (a `Date` in a property list). Delete all
  /// sends a context with it alone, so the old snapshot goes with it.
  public static let erasedAt = "erasedAt"
  /// `transferUserInfo`: a `WatchWorkout`, from either side.
  public static let workout = "workout"
  /// `transferUserInfo` from the phone: a `WatchReply`.
  public static let reply = "reply"
  /// `sendMessage` (or the queue) from a Watch without a snapshot: the phone
  /// sends it even when unchanged, since the Watch can lose its copy (a
  /// reinstall) while the phone's application context still holds it.
  public static let needSnapshot = "needSnapshot"
  /// The workout's id beside its data, so a queued older copy can be
  /// cancelled without decoding it.
  public static let workoutId = "id"

  // Dates as Double seconds (JSONEncoder's default): exact both ways, so
  // a change time sent back compares equal to the one kept.
  public static func encode<T: Encodable>(_ value: T) throws -> Data { try JSONEncoder().encode(value) }
  public static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T { try JSONDecoder().decode(type, from: data) }
}

extension WatchGym {
  /// The two copies hold the same workout: the same sets (by id: exercise,
  /// numbers as the phone saves them, change time), removals, list, Done
  /// and Delete. Set order and the template id are left out: the phone
  /// keeps sets by position and drops a template deleted there.
  /// `newExercises` is left out: the phone's copy never carries it (they
  /// are in its exercises once taken in), so comparing it would never
  /// match and the Watch would send the workout forever.
  public static func sameContent(_ a: WatchWorkout, _ b: WatchWorkout) -> Bool {
    func sets(_ w: WatchWorkout) -> [String: SetKey] {
      Dictionary(w.sets.map { ($0.id, SetKey($0)) }, uniquingKeysWith: { x, _ in x })
    }
    return a.id == b.id && a.startedAt == b.startedAt && a.exerciseIds == b.exerciseIds
      && a.exercisesChangedAt == b.exercisesChangedAt && sets(a) == sets(b) && a.removed == b.removed
      && a.finishedAt == b.finishedAt && a.doneChangedAt == b.doneChangedAt && a.deleted == b.deleted
  }

  /// A set as the phone stores it: "5" and "5,0" or "" and "0" are the same.
  struct SetKey: Equatable {
    let exerciseId: String
    let reps: Int
    let kg: Double
    let isWarmup: Bool
    let rir: Int?
    let done: Bool
    let doneAt: String?
    let changedAt: Date

    init(_ s: WatchSet) {
      exerciseId = s.exerciseId
      reps = max(0, SessionSets.parseInt(s.row.reps) ?? 0)
      kg = max(0, s.row.kg ?? 0)
      isWarmup = s.row.isWarmup
      rir = s.row.rir.isEmpty ? nil : SessionSets.parseInt(s.row.rir)
      // The phone saves a row only with numbers and shows each saved one as
      // done; a row ticked with none (0 reps, no kg) is empty to it.
      done = hasNumbers(s.row)
      doneAt = done && s.row.done ? s.row.doneAt : nil
      changedAt = s.changedAt
    }
  }

  /// The Watch takes the phone's copy of a workout (a reply, or an edit
  /// made on the phone): merged into its own, `mine` the receiver.
  /// `phoneHasAll`: the phone's copy already holds everything, so nothing
  /// needs sending; otherwise the Watch has changes the phone hasn't seen.
  public static func takePhoneCopy(mine: WatchWorkout?, phone: WatchWorkout) -> (workout: WatchWorkout, phoneHasAll: Bool) {
    guard let mine else { return (phone, true) }
    let merged = merge(mine, phone)
    // Deleted there is final, and the phone's deleted copy carries no sets
    // or list, so it never matches ours: without this the Watch would send
    // a deleted workout again at every snapshot (seen in the join, wave 3).
    return (merged, phone.deleted || sameContent(merged, phone))
  }

  /// Delete all on the phone (finding 6 of docs/audit-delete-all-plan.md):
  /// what began before `erasedAt` belongs to the data it erased. On the
  /// Watch: a kept workout by its start, the snapshot by when it was made.
  /// A repeat of the same `erasedAt` then finds nothing left to clear, so
  /// the Watch keeps no record of the last one.
  public static func erased(_ startedOrMade: Date, erasedAt: Date) -> Bool { startedOrMade < erasedAt }

  /// The Watch's kept workouts (running, finished, copies not confirmed)
  /// that Delete all erased, by id: each goes from every list it is in.
  public static func erasedIds(_ kept: [WatchWorkout], erasedAt: Date) -> Set<String> {
    Set(kept.filter { erased($0.startedAt, erasedAt: erasedAt) }.map(\.id))
  }

  /// The phone refuses a workout from the Watch as erased: it began before
  /// Delete all and the database doesn't already hold it. One it holds (a
  /// backup file restored after Delete all) still syncs.
  public static func phoneRefusesAsErased(_ w: WatchWorkout, erasedAt: Date?, inDatabase: Bool) -> Bool {
    guard let erasedAt, !inDatabase else { return false }
    return erased(w.startedAt, erasedAt: erasedAt)
  }

  /// The Start screen's finished workouts: the refused ones (shown first,
  /// with Delete workout) and the ones not on the iPhone yet (shown last);
  /// a sent one shows in neither. A workout with no state counts as not sent.
  public static func startLists(_ unsent: [WatchWorkout], states: [String: SendState]) -> (
    refused: [WatchWorkout], notSent: [WatchWorkout]
  ) {
    let state = { (w: WatchWorkout) in states[w.id] ?? .notSent }
    return (unsent.filter { state($0).isRefused }, unsent.filter { state($0) == .notSent })
  }

  /// The phone's open workout screen after a Watch change: the saved rows
  /// (each exercise's sets as the database now holds them, merged with the
  /// Watch's) in the saved list's order, then the screen's own rows that
  /// were never saved (empty planned rows, + Set), and any exercise only
  /// the screen has. A saved row the screen had and the database no longer
  /// has was removed on the Watch, so it goes.
  public static func takeIn(screen: SessionSets.Plan, saved: SessionSets.Plan) -> SessionSets.Plan {
    var ids = saved.ids
    for id in screen.ids where !ids.contains(id) { ids.append(id) }
    var rows: [String: [SetRow]] = [:]
    for ex in ids {
      let savedRows = saved.rowsByEx[ex] ?? []
      let savedIds = Set(savedRows.map(\.id))
      let unsaved = (screen.rowsByEx[ex] ?? []).filter { !savedIds.contains($0.id) && !hasNumbers($0) }
      // An exercise with nothing saved keeps the screen's planned rows.
      rows[ex] = savedRows + unsaved
    }
    return (ids, rows)
  }

  /// A Watch workout's rows on the phone's screen for one exercise: its
  /// saved sets, then the Watch's empty rows by their own ids (`planned`, in
  /// the Watch's order), so a number typed on the phone fills the Watch's
  /// row instead of adding one beside it. nil: the Watch has no rows for it
  /// (the screen's own planned rows then).
  public static func screenRows(saved: [SetRow], planned: [String]) -> [SetRow]? {
    let have = Set(saved.map(\.id))
    let rows = saved + planned.filter { !have.contains($0) }.map { SetRow(id: $0) }
    return rows.isEmpty ? nil : rows
  }

  /// An edit on the phone while a Watch change waited to be taken in: the
  /// screen takes it in first (`takenIn`, one exercise's rows), then the
  /// rows the user just changed (`before` → `after`) go back over it as the
  /// later change; a row the user removed stays removed, and one the Watch
  /// removed comes back only if the user just edited it.
  public static func keepEdits(takenIn: [SetRow], before: [SetRow], after: [SetRow]) -> [SetRow] {
    let old = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let kept = Set(after.map(\.id))
    let edited = Dictionary(after.filter { old[$0.id] != $0 }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var rows = takenIn.filter { kept.contains($0.id) || old[$0.id] == nil }.map { edited[$0.id] ?? $0 }
    let have = Set(rows.map(\.id))
    rows += after.filter { edited[$0.id] != nil && !have.contains($0.id) }
    return rows
  }
}
