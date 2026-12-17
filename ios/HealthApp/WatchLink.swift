// The phone's side of WatchConnectivity (docs/watch-gym-plan.md step 2):
// the snapshot the Watch trains from by `updateApplicationContext` (the
// system keeps the latest for the Watch), each workout from the Watch
// applied through `UserSession.write` and answered (applied, the merged
// copy, refused with the reason, or not ready), and a phone edit to a Watch
// workout sent back; answers and edits go by `sendMessage` in reach, else
// (or when the message fails) by the `transferUserInfo` queue. The rules both sides share are
// HealthCore's WatchGymLink.swift; the data side is WatchGymData.swift.
// Nothing from the Watch is written into the demo. A workout this app can't
// decode is refused as from a newer Watch app (`WatchReply.phoneTooOld`).
// A Watch without a snapshot asks for it (`needSnapshot`): sent at the next
// afterSave even when unchanged, since the application context can hold a
// copy the Watch lost in a reinstall (2026-11-28).
// Delete all (docs/audit-delete-all-plan.md step 3): its time, `erasedAt`,
// is kept in UserDefaults (not one of the keys Delete all resets) and goes
// with every application context; Delete all itself sends a context with
// it alone. A Watch workout begun before it that the database doesn't hold
// is refused as erased, and the Watch clears it.
import Foundation
import HealthCore
import HealthData
import Observation
import WatchConnectivity

/// What Settings → Devices → Watch app shows, kept current from the delegate.
@Observable final class WatchLinkState {
  var activated = false
  var paired = false
  var installed = false
  /// When the phone last handed the system a snapshot for the Watch; not
  /// proof that the Watch has it.
  var lastSent: Date? = UserDefaults.standard.object(forKey: WatchLinkState.sentKey) as? Date

  static let sentKey = "watchSnapshotSentAt"

  func status(demo: Bool) -> WatchAppStatus? {
    WatchAppStatus.pick(demo: demo, supported: WCSession.isSupported(), activated: activated, paired: paired, installed: installed)
  }
}

final class WatchLink: NSObject, WCSessionDelegate {
  static let shared = WatchLink()
  let state = WatchLinkState()
  private weak var app: AppModel?
  /// The Watch asked for the snapshot: the next send ignores "unchanged".
  /// In memory only: the Watch asks again each time its app comes to the front.
  private var watchAsked = false

  /// Set in `HealthApp.init`, before launch ends, so a workout the system
  /// wakes the app for is received.
  func start(app: AppModel) {
    self.app = app
    guard WCSession.isSupported() else { return }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  /// The phone's data open for the Watch: not the first screen, not the demo.
  private var session: UserSession? {
    guard let app, case .open(let session) = app.phase, !session.isDemo else { return nil }
    return session
  }

  private var watchThere: Bool {
    let wc = WCSession.default
    return WCSession.isSupported() && wc.activationState == .activated && wc.isPaired && wc.isWatchAppInstalled
  }

  // MARK: - Sending (after every save: AppModel `afterSave`)

  /// The snapshot when it changed, then the phone's edits to Watch workouts.
  func afterSave(_ session: UserSession) async {
    guard !session.isDemo, watchThere else { return }
    let database = session.database
    let sent = WCSession.default.applicationContext[WatchLinkPayload.snapshot] as? Data
    let asked = watchAsked
    let (snapshot, edits) = await Task.detached(priority: .utility) { () -> (Data?, [WatchWorkout]) in
      let edits = (try? database.watchWorkoutsToSend()) ?? []
      guard let snap = try? database.watchGymSnapshot() else { return (nil, edits) }
      let old = sent.flatMap { try? WatchLinkPayload.decode(WatchGymSnapshot.self, $0) }
      if !asked, let old, WatchLink.same(old, snap) { return (nil, edits) }
      return (try? WatchLinkPayload.encode(snap), edits)
    }.value
    // A new madeAt makes even an unchanged snapshot a new context, so the
    // system delivers it.
    if let snapshot, (try? WCSession.default.updateApplicationContext(context(snapshot))) != nil {
      watchAsked = false
      let now = Date()
      state.lastSent = now
      UserDefaults.standard.set(now, forKey: WatchLinkState.sentKey)
    }
    let queued = edits.filter(send)
    if !queued.isEmpty {
      await Task.detached(priority: .utility) { try? database.watchWorkoutsSent(queued) }.value
    }
  }

  // MARK: - Delete all

  static let erasedKey = "watchErasedAt"

  /// When Delete all last ran on this phone; nil: never.
  var erasedAt: Date? { UserDefaults.standard.object(forKey: WatchLink.erasedKey) as? Date }

  /// An application context: the snapshot (none right after Delete all)
  /// and `erasedAt` once Delete all has run.
  private func context(_ snapshot: Data?) -> [String: Any] {
    var context: [String: Any] = [:]
    if let snapshot { context[WatchLinkPayload.snapshot] = snapshot }
    if let erasedAt { context[WatchLinkPayload.erasedAt] = erasedAt.timeIntervalSince1970 }
    return context
  }

  /// Delete all's phone part ran: the time kept, and a context with it alone
  /// replaces the one holding the erased data's snapshot. A Watch not there
  /// now gets it with the next database's first snapshot.
  func deleteAllRan(at now: Date = Date()) {
    UserDefaults.standard.set(now, forKey: WatchLink.erasedKey)
    watchAsked = false
    guard watchThere else { return }
    try? WCSession.default.updateApplicationContext(context(nil))
  }

  /// The same snapshot but for when it was made.
  nonisolated static func same(_ a: WatchGymSnapshot, _ b: WatchGymSnapshot) -> Bool {
    a.templates == b.templates && a.exercises == b.exercises && a.showRir == b.showRir
      && a.restAfterLastSet == b.restAfterLastSet && a.accent == b.accent
  }

  /// Sends a workout copy to the Watch; an older copy still queued is cancelled.
  private func send(_ w: WatchWorkout) -> Bool {
    guard let data = try? WatchLinkPayload.encode(w) else { return false }
    transfer(data, key: WatchLinkPayload.workout, id: w.id)
    return true
  }

  private func reply(_ r: WatchReply) {
    guard let data = try? WatchLinkPayload.encode(r) else { return }
    transfer(data, key: WatchLinkPayload.reply, id: r.workoutId)
  }

  private func transfer(_ data: Data, key: String, id: String) {
    let wc = WCSession.default
    let info: [String: Any] = [key: data, WatchLinkPayload.workoutId: id]
    for t in wc.outstandingUserInfoTransfers
    where t.userInfo[key] != nil && (t.userInfo[WatchLinkPayload.workoutId] as? String) == id {
      t.cancel()
    }
    // In reach: at once (queued transfers never arrived between Simulators);
    // a failed message falls back to the queue.
    guard wc.isReachable else {
      wc.transferUserInfo(info)
      return
    }
    wc.sendMessage(info, replyHandler: nil, errorHandler: WatchLink.queueOnFailure(data, key: key, id: id))
  }

  /// @Sendable so it doesn't inherit the main actor: WatchConnectivity calls
  /// it on its own queue, where a main-actor closure traps (as in Theme.swift).
  nonisolated static func queueOnFailure(_ data: Data, key: String, id: String) -> @Sendable (Error) -> Void {
    { _ in _ = WCSession.default.transferUserInfo([key: data, WatchLinkPayload.workoutId: id]) }
  }

  // MARK: - Receiving

  /// A workout from the Watch: applied on the phone's data and answered. One
  /// this app can't decode (a newer Watch app's) is refused by the id sent
  /// beside it, so the Watch says why and keeps it to send again (9a).
  private func receive(_ data: Data, id: String?) {
    guard let w = try? WatchLinkPayload.decode(WatchWorkout.self, data) else {
      if let id { reply(WatchReply(workoutId: id, result: .refused, reason: WatchReply.phoneTooOld)) }
      return
    }
    guard let session else { return reply(WatchReply(workoutId: w.id, result: .notReady)) }
    let erasedAt = erasedAt
    do {
      switch try session.write({ try $0.applyWatchWorkout(w, erasedAt: erasedAt) }) {
      case .applied: reply(WatchReply(workoutId: w.id, result: .applied, workout: w))
      case .merged(let copy): reply(WatchReply(workoutId: w.id, result: .merged, workout: copy))
      case .refused(let reason): reply(WatchReply(workoutId: w.id, result: .refused, reason: reason))
      case .erased: reply(WatchReply(workoutId: w.id, result: .refused, erased: erasedAt))
      }
    } catch {
      // A change that failed (the database busy or closing): sent again later.
      reply(WatchReply(workoutId: w.id, result: .notReady))
    }
  }

  /// The Watch came into reach or its app was installed: what it lacks.
  private func watchChanged() {
    let wc = WCSession.default
    state.activated = wc.activationState == .activated
    state.paired = wc.isPaired
    state.installed = wc.isWatchAppInstalled
    guard let session else { return sendErasedIfMissed() }
    Task { await afterSave(session) }
  }

  /// The Watch wasn't there at Delete all and no database is open yet: the
  /// context still holds the erased data's snapshot, so `erasedAt` goes now.
  private func sendErasedIfMissed() {
    guard let erasedAt, watchThere,
      WCSession.default.applicationContext[WatchLinkPayload.erasedAt] as? Double != erasedAt.timeIntervalSince1970
    else { return }
    try? WCSession.default.updateApplicationContext(context(nil))
  }

  /// The Watch has no snapshot: the next send goes even if unchanged. In the
  /// demo or on the first screen it waits for a real session's afterSave.
  private func watchAskedForSnapshot() {
    watchAsked = true
    watchChanged()
  }

  // MARK: - WCSessionDelegate (called off the main thread)

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    self.session(session, didReceiveUserInfo: message)
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    if userInfo[WatchLinkPayload.needSnapshot] != nil {
      Task { @MainActor in WatchLink.shared.watchAskedForSnapshot() }
      return
    }
    guard let data = userInfo[WatchLinkPayload.workout] as? Data else { return }
    let id = userInfo[WatchLinkPayload.workoutId] as? String
    Task { @MainActor in WatchLink.shared.receive(data, id: id) }
  }

  nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
    Task { @MainActor in WatchLink.shared.watchChanged() }
  }

  nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
    Task { @MainActor in WatchLink.shared.watchChanged() }
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    Task { @MainActor in WatchLink.shared.watchChanged() }
  }

  nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

  /// Another Watch was paired: activate again for it.
  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }
}
