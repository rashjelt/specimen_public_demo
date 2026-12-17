// The Watch's side of WatchConnectivity (docs/watch-gym-plan.md step 2):
// the phone's snapshot arrives as its application context; each workout
// copy goes by `sendMessage` when the phone is in reach, else (or when the
// message fails) by `transferUserInfo`, queued by the system with an older
// copy of the same workout still queued cancelled; the phone's replies and
// its own edits arrive the same way.
// Every copy not yet confirmed is sent again when the phone comes into
// reach or a snapshot arrives (WatchModel `resend`).
// The context also carries `erasedAt` once Delete all ran on the phone
// (WatchModel `receiveErased`, docs/audit-delete-all-plan.md step 3).
import Foundation
import HealthCore
import WatchConnectivity

final class PhoneLink: NSObject, WCSessionDelegate {
  static let shared = PhoneLink()
  private weak var model: WatchModel?

  func attach(_ model: WatchModel) {
    self.model = model
    guard WCSession.isSupported() else { return }
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  /// Sent to the phone. Before activation nothing is sent: its end sends
  /// every pending copy.
  func send(_ w: WatchWorkout) {
    let wc = WCSession.default
    guard WCSession.isSupported(), wc.activationState == .activated, let data = try? WatchLinkPayload.encode(w) else { return }
    for t in wc.outstandingUserInfoTransfers where (t.userInfo[WatchLinkPayload.workoutId] as? String) == w.id {
      t.cancel()
    }
    let info: [String: Any] = [WatchLinkPayload.workout: data, WatchLinkPayload.workoutId: w.id]
    // In reach: at once (it wakes the phone app; queued transfers never arrived
    // between Simulators). A failed message falls back to the queue.
    guard wc.isReachable else {
      wc.transferUserInfo(info)
      return
    }
    wc.sendMessage(info, replyHandler: nil, errorHandler: PhoneLink.queueOnFailure(data, id: w.id))
  }

  /// No snapshot on the Watch (first start, or lost in a reinstall while the
  /// phone thinks it was sent): asked for at once when in reach, which wakes
  /// the phone app; else, or when the message fails, by the queue, which the
  /// phone takes the next time its app runs. Called from `resend`: at
  /// activation, back in reach and each time the app comes to the front.
  func askForSnapshot() {
    let wc = WCSession.default
    guard WCSession.isSupported(), wc.activationState == .activated else { return }
    let info: [String: Any] = [WatchLinkPayload.needSnapshot: true]
    for t in wc.outstandingUserInfoTransfers where t.userInfo[WatchLinkPayload.needSnapshot] != nil {
      t.cancel()
    }
    guard wc.isReachable else {
      wc.transferUserInfo(info)
      return
    }
    wc.sendMessage(info, replyHandler: nil, errorHandler: PhoneLink.askOnFailure)
  }

  /// Workouts Delete all erased: copies still queued for the phone are dropped.
  func cancel(_ ids: Set<String>) {
    guard WCSession.isSupported() else { return }
    for t in WCSession.default.outstandingUserInfoTransfers
    where (t.userInfo[WatchLinkPayload.workoutId] as? String).map(ids.contains) == true {
      t.cancel()
    }
  }

  /// @Sendable so it doesn't inherit the main actor: WatchConnectivity calls
  /// it on its own queue, where a main-actor closure traps (as in Theme.swift).
  nonisolated static func queueOnFailure(_ data: Data, id: String) -> @Sendable (Error) -> Void {
    { _ in _ = WCSession.default.transferUserInfo([WatchLinkPayload.workout: data, WatchLinkPayload.workoutId: id]) }
  }

  nonisolated static let askOnFailure: @Sendable (Error) -> Void = { _ in
    _ = WCSession.default.transferUserInfo([WatchLinkPayload.needSnapshot: true])
  }

  // MARK: - WCSessionDelegate (called off the main thread)

  nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
    let (erasedAt, snapshot) = PhoneLink.read(session.receivedApplicationContext)
    Task { @MainActor in
      PhoneLink.take(erasedAt, snapshot)
      PhoneLink.shared.model?.resend()
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
    let (erasedAt, snapshot) = PhoneLink.read(context)
    Task { @MainActor in PhoneLink.take(erasedAt, snapshot) }
  }

  nonisolated static func read(_ context: [String: Any]) -> (erasedAt: Date?, snapshot: Data?) {
    ((context[WatchLinkPayload.erasedAt] as? Double).map(Date.init(timeIntervalSince1970:)), context[WatchLinkPayload.snapshot] as? Data)
  }

  /// A context: Delete all's time first (it clears the snapshot made before
  /// it), then the snapshot, if any (none right after Delete all).
  static func take(_ erasedAt: Date?, _ snapshot: Data?) {
    if let erasedAt { shared.model?.receiveErased(erasedAt) }
    if let snapshot { shared.model?.receiveSnapshot(snapshot) }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    self.session(session, didReceiveUserInfo: message)
  }

  nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    if let data = userInfo[WatchLinkPayload.reply] as? Data {
      Task { @MainActor in PhoneLink.shared.model?.receiveReply(data) }
    } else if let data = userInfo[WatchLinkPayload.workout] as? Data {
      Task { @MainActor in PhoneLink.shared.model?.receivePhoneCopy(data) }
    }
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    guard session.isReachable else { return }
    Task { @MainActor in PhoneLink.shared.model?.resend() }
  }
}
