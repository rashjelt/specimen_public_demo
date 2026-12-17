// A Watch workout left open (docs/decisions.md 2026-12-09 "A Watch workout
// left open"): its Apple Health recording would run, and be restarted at
// every launch, until Finish. One untouched for `forgottenAfterMinutes`
// ends as if Finish had been tapped just after its last change.
import Foundation

extension WatchGym {
  /// Your 1a (2026-12-09): no change for 2 h. A product choice, not a
  /// science number: real rests last minutes, and 2 h of extra recording costs little.
  public static let forgottenAfterMinutes = 120.0

  /// The workout's last change on either device: Start, an exercise added
  /// (a made one too), a set logged, edited or removed. Phone edits carry
  /// the phone's own time once merged in.
  public static func lastChange(_ w: WatchWorkout) -> Date {
    var last = max(w.startedAt, w.exercisesChangedAt)
    for s in w.sets where s.changedAt > last { last = s.changedAt }
    for t in w.removed.values where t > last { last = t }
    return last
  }

  /// When an open workout counts as forgotten (the Watch's timer fires here).
  public static func forgottenAt(_ w: WatchWorkout, after minutes: Double = forgottenAfterMinutes) -> Date {
    lastChange(w).addingTimeInterval(minutes * 60)
  }

  /// nil while the workout is still in use; else its Done. One second after
  /// the last change, because the phone takes an end equal to the last ✓
  /// as one a later Done may replace (`SessionSets.isFinished`).
  public static func forgotten(_ w: WatchWorkout, now: Date, after minutes: Double = forgottenAfterMinutes) -> Date? {
    guard !w.isDone, !(now < forgottenAt(w, after: minutes)) else { return nil }
    return lastChange(w).addingTimeInterval(1)
  }

  /// Whether a forgotten workout's recording holds any of it: not when the
  /// recording started after its Done (restarted at a relaunch, or still
  /// starting), so it is thrown away rather than saved as an empty stretch.
  public static func recordingHoldsWorkout(done: Date, recordingStart: Date) -> Bool {
    done > recordingStart
  }
}
