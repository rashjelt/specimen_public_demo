// The workout's recording to Apple Health (docs/watch-gym-plan.md step 4,
// answer 2a): an HKWorkoutSession, traditional strength training indoors,
// from Start to Finish. It keeps the app running with the wrist down, and the
// saved workout reaches the phone's Apple Health import as the Recorded
// workout. Only the model's hooks drive it; a refused permission or a
// failed start never stops logging (`model.setRecordingFailed`); a recording
// Finish couldn't save shows on Start (`recordingNotSaved`). While it
// runs, watchOS shows its own card in the Smart Stack (elapsed time and a
// pause button that does nothing, seen 2026-11-26); no API hides it.
//
// The rest's end with the wrist down is tapped here too: while a recording
// runs, by the wrist tap when the app isn't in front (the rest screen taps
// when it is); without one the app may be suspended, so a notification.
//
// A workout left open ends here too (docs/decisions.md 2026-12-09 "A Watch
// workout left open"): untouched for `WatchGym.forgottenAfterMinutes`, it
// finishes at its last change, so its recording stops instead of running,
// and restarting at each launch, for days.
import Foundation
import HealthCore
import HealthKit
import Observation
import UserNotifications
import WatchKit
import os

final class WorkoutRun: NSObject {
  private enum Phase {
    case idle
    /// Asking for the permission or starting; the gym workout's id.
    case starting(String)
    case running(String, HKWorkoutSession, HKLiveWorkoutBuilder)
  }

  private let store = HKHealthStore()
  private weak var model: WatchModel?
  private var phase = Phase.idle
  /// The gym workout ended while its recording was still starting.
  private var endAfterStart: WorkoutEnd?
  /// The session reported a failure while it was still starting
  /// (`startActivity` can't throw; HealthKit tells the delegate instead).
  private var failedWhileStarting = false
  private var restTap: Task<Void, Never>?
  /// `recover()` has run: before that, ending a workout would race its
  /// adopting the session (it would find no workout and discard it).
  private var recovered = false
  private var forgetTimer: Task<Void, Never>?
  /// The workout ending now was left open (`checkForgotten`).
  private var endingForgotten = false
  private let log = Logger(subsystem: "fi.rashjelt.health.watchkitapp", category: "WorkoutRun")
  private static let restNotice = "rest-over"
  private static let autoEndedKey = "workoutAutoEnded"
  /// A failed write to the Watch's file leaves the workout open; tried again after this.
  private static let forgetRetrySeconds = 600.0
  /// Debug only: `SIMCTL_CHILD_SPECIMEN_FORGET_MINUTES=1` ends a workout left
  /// open after 1 min, to see it on the Simulator.
  private static let forgetMinutes: Double = {
    #if DEBUG
      if let m = ProcessInfo.processInfo.environment["SPECIMEN_FORGET_MINUTES"].flatMap(Double.init), m > 0 { return m }
    #endif
    return WatchGym.forgottenAfterMinutes
  }()

  func attach(to model: WatchModel) {
    self.model = model
    model.onWorkoutStarted = { [weak self] w in self?.workoutStarted(w.id) }
    model.onWorkoutEnded = { [weak self] w, end in self?.workoutEnded(w, end) }
    if UserDefaults.standard.bool(forKey: Self.notSavedKey) { model.recordingNotSaved = true }
    if UserDefaults.standard.bool(forKey: Self.autoEndedKey) { model.workoutAutoEnded = true }
    watchRest()
    watchForgotten()
    Task { await recover() }
  }

  /// Answer 8a of docs/audit-save-failures-plan.md: the Start list says so
  /// until the next workout starts, kept over a relaunch.
  private static let notSavedKey = "recordingNotSaved"

  private func notSaved(_ failed: Bool) {
    model?.recordingNotSaved = failed
    UserDefaults.standard.set(failed, forKey: Self.notSavedKey)
  }

  /// Your 4a (2026-12-09): Start's grey line until the next workout starts, kept over a relaunch.
  private func autoEnded(_ ended: Bool) {
    model?.workoutAutoEnded = ended
    UserDefaults.standard.set(ended, forKey: Self.autoEndedKey)
  }

  // MARK: The hooks

  private func workoutStarted(_ id: String) {
    // One recording at a time (HealthKit allows one session).
    notSaved(false)
    autoEnded(false)
    guard case .idle = phase else { return }
    phase = .starting(id)
    endAfterStart = nil
    failedWhileStarting = false
    Task { await begin(id) }
  }

  private func workoutEnded(_ w: WatchWorkout, _ end: WorkoutEnd) {
    model?.setRecordingFailed(false)
    switch phase {
    case .starting(let started) where started == w.id:
      // Left open while its recording was still starting: the recording
      // began after the workout's last change, so it holds none of it.
      endAfterStart = endingForgotten ? .discarded : end
    case .running(let running, let session, let builder) where running == w.id:
      phase = .idle
      let start = builder.startDate ?? session.startDate ?? .distantPast
      let holds = !endingForgotten || w.finishedAt.map { WatchGym.recordingHoldsWorkout(done: $0, recordingStart: start) } == true
      Task { await stop(session, builder, holds ? end : .discarded, done: w.finishedAt) }
    default:
      break
    }
  }

  // MARK: Starting and ending

  private func begin(_ id: String) async {
    do {
      let (session, builder) = try await startSession()
      if failedWhileStarting {
        phase = .idle
        await stop(session, builder, .discarded)
        throw RunError.failedWhileStarting
      }
      if let end = endAfterStart {
        // Finish or Delete came while it started: never leave it running.
        phase = .idle
        await stop(session, builder, end)
        return
      }
      phase = .running(id, session, builder)
      model?.setRecordingFailed(false)
      log.info("recording started")
    } catch {
      let ended = endAfterStart != nil
      phase = .idle
      log.error("recording not started: \(error.localizedDescription, privacy: .public)")
      if !ended { model?.setRecordingFailed(true) }
    }
    restChanged()
  }

  private func startSession() async throws -> (HKWorkoutSession, HKLiveWorkoutBuilder) {
    guard HKHealthStore.isHealthDataAvailable() else { throw RunError.noHealthData }
    let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
    try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: read)
    // Asking never says whether reading was allowed; saving the workout is what matters.
    guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
      throw RunError.notAllowed
    }
    let config = HKWorkoutConfiguration()
    config.activityType = .traditionalStrengthTraining
    config.locationType = .indoor
    let session = try HKWorkoutSession(healthStore: store, configuration: config)
    let builder = session.associatedWorkoutBuilder()
    builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
    session.delegate = self
    let start = Date()
    session.startActivity(with: start)
    do {
      try await builder.beginCollection(at: start)
    } catch {
      session.end()
      builder.discardWorkout()
      throw error
    }
    return (session, builder)
  }

  /// `.finished` saves the workout to Apple Health; `.discarded` throws it away.
  /// `done`: the gym workout's Done, where the recording ends
  /// (`GymWindow.recordingEnd`), so a phone Done heard late doesn't lengthen it.
  private func stop(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder, _ end: WorkoutEnd, done: Date? = nil) async {
    let at = GymWindow.recordingEnd(done: done, start: builder.startDate ?? session.startDate ?? .distantPast, now: Date())
    session.end()
    do {
      try await builder.endCollection(at: at)
      switch end {
      case .finished:
        _ = try await builder.finishWorkout()
        log.info("recording saved")
      case .discarded:
        builder.discardWorkout()
        log.info("recording discarded")
      }
    } catch {
      // The gym workout is already done and logged; only Apple Health lacks it.
      builder.discardWorkout()
      log.error("recording not saved: \(error.localizedDescription, privacy: .public)")
      if end == .finished { notSaved(true) }
    }
    restChanged()
  }

  /// After a relaunch: a session still running carries on if a gym workout
  /// is open, else it ends unsaved. An open gym workout with no session gets
  /// a new one (from now: what ran before the relaunch is lost), unless it
  /// was left open: then it ends with no new recording. A recovered session
  /// is adopted first, so ending it goes the way Finish does.
  private func recover() async {
    if let session = await recoveredSession() {
      let builder = session.associatedWorkoutBuilder()
      if case .idle = phase, let id = model?.workout?.id {
        session.delegate = self
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: session.workoutConfiguration)
        phase = .running(id, session, builder)
        log.info("recording recovered")
        restChanged()
      } else {
        await stop(session, builder, .discarded)
      }
    } else if case .idle = phase, let w = model?.workout,
      WatchGym.forgotten(w, now: Date(), after: Self.forgetMinutes) == nil
    {
      workoutStarted(w.id)
    }
    recovered = true
    checkForgotten()
    forgetChanged()
  }

  private func recoveredSession() async -> HKWorkoutSession? {
    await withCheckedContinuation { done in
      store.recoverActiveWorkoutSession { session, _ in
        nonisolated(unsafe) let session = session
        done.resume(returning: session)
      }
    }
  }

  // MARK: A workout left open

  private func watchForgotten() {
    withObservationTracking {
      _ = model?.workout
    } onChange: { [weak self] in
      Task { @MainActor in
        self?.forgetChanged()
        self?.watchForgotten()
      }
    }
  }

  /// The timer to the moment the open workout counts as left open, set
  /// again on every change to it (the session keeps the app running).
  private func forgetChanged() {
    forgetTimer?.cancel()
    forgetTimer = nil
    guard recovered, let w = model?.workout else { return }
    forget(after: WatchGym.forgottenAt(w, after: Self.forgetMinutes).timeIntervalSinceNow)
  }

  private func forget(after wait: TimeInterval) {
    forgetTimer = Task { [weak self] in
      if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
      guard !Task.isCancelled else { return }
      self?.checkForgotten()
    }
  }

  /// Ends the open workout as Finish would, at its last change, if it was
  /// left untouched: at launch once `recover()` has run, on the timer, and
  /// when the app comes to the front (`HealthWatchApp`).
  func checkForgotten() {
    guard recovered, let model, let w = model.workout,
      let done = WatchGym.forgotten(w, now: Date(), after: Self.forgetMinutes)
    else { return }
    endingForgotten = true
    model.finish(at: done, quiet: true)
    endingForgotten = false
    guard model.workout?.id != w.id else {
      // The Watch's file refused the write: still open and recording.
      log.error("workout left open not ended: the Watch's file refused it")
      forgetTimer?.cancel()
      forget(after: Self.forgetRetrySeconds)
      return
    }
    autoEnded(true)
    log.info("workout left open ended at its last change")
  }

  // MARK: Rest's end

  private func watchRest() {
    withObservationTracking {
      _ = model?.restEndsAt
    } onChange: { [weak self] in
      Task { @MainActor in
        self?.restChanged()
        self?.watchRest()
      }
    }
    restChanged()
  }

  private func restChanged() {
    restTap?.cancel()
    restTap = nil
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [Self.restNotice])
    guard let model, model.workout != nil, let end = model.restEndsAt else { return }
    let wait = end.timeIntervalSinceNow
    guard wait > 0 else { return }
    switch phase {
    case .running:
      restTap = Task {
        try? await Task.sleep(for: .seconds(wait))
        guard !Task.isCancelled, WKApplication.shared().applicationState != .active else { return }
        WKInterfaceDevice.current().play(.notification)
      }
    case .idle:
      let name = model.restExerciseId.flatMap { model.exercise($0)?.name }
      Task { await notify(after: wait, name: name) }
    case .starting:
      // begin() calls this again once the recording runs or has failed.
      break
    }
  }

  /// Shown only while the app isn't in front (no notification delegate).
  private func notify(after wait: TimeInterval, name: String?) async {
    let center = UNUserNotificationCenter.current()
    guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
    let content = UNMutableNotificationContent()
    content.title = name.map { "Rest over: \($0)" } ?? "Rest over"
    content.sound = .default
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, wait), repeats: false)
    try? await center.add(UNNotificationRequest(identifier: Self.restNotice, content: content, trigger: trigger))
  }

  private enum RunError: Error {
    case noHealthData
    case notAllowed
    case failedWhileStarting
  }
}

extension WorkoutRun: HKWorkoutSessionDelegate {
  nonisolated func workoutSession(
    _ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
    from fromState: HKWorkoutSessionState, date: Date
  ) {}

  /// The system stopped the session mid-workout: logging goes on without it.
  nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
    let failed = ObjectIdentifier(workoutSession)
    Task { @MainActor in self.sessionFailed(failed) }
  }

  private func sessionFailed(_ failed: ObjectIdentifier) {
    // Only one session is ever starting, so a failure now is its.
    if case .starting = phase {
      failedWhileStarting = true
      return
    }
    guard case .running(_, let session, let builder) = phase, ObjectIdentifier(session) == failed else { return }
    phase = .idle
    model?.setRecordingFailed(true)
    log.error("recording failed while running")
    Task { await stop(session, builder, .discarded) }
  }
}
