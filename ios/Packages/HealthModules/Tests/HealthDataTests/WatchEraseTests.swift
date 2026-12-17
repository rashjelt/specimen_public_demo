// Delete all and the Watch (docs/audit-delete-all-plan.md step 3): the
// phone refuses a Watch workout begun before Delete all that its database
// doesn't hold, and saves nothing of it. On the Gym seed of TrainTests
// (`gym()`); a separate file because WatchGymDataTests is near 400 lines.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

/// 2026-11-08T10:00:00Z, the morning after the seed's last workout.
private let start = Date(timeIntervalSince1970: 1_794_132_000)

private func started(_ d: LocalDatabase, id: String, at: Date) throws -> WatchWorkout {
  let snap = try d.watchGymSnapshot(now: at)
  let w = WatchGym.start(id: id, template: snap.templates.first, snapshot: snap, at: at)
  return try #require(
    WatchGym.logSet(
      w, SetPlace(exerciseId: "bench", index: 0), draft: SetDraft(kg: 60, reps: 8), hint: nil, showRir: false, at: at.addingTimeInterval(60)))
}

private func sessions(_ d: LocalDatabase, _ id: String) throws -> Int {
  try d.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_sessions WHERE id = ?", arguments: [id]) ?? 0 }
}

@Suite struct WatchEraseTests {
  @Test func aWorkoutFromBeforeDeleteAllIsRefusedUnlessTheDatabaseHoldsIt() throws {
    let d = try gym()
    let erasedAt = start.addingTimeInterval(600)
    // Begun before Delete all, unknown here: refused, nothing saved.
    let old = try started(d, id: "old", at: start)
    #expect(try d.applyWatchWorkout(old, erasedAt: erasedAt, now: erasedAt.addingTimeInterval(60)) == .erased)
    #expect(try sessions(d, "old") == 0)
    // Begun after it: saved.
    let new = try started(d, id: "new", at: erasedAt.addingTimeInterval(1))
    #expect(try d.applyWatchWorkout(new, erasedAt: erasedAt, now: erasedAt.addingTimeInterval(120)) == .applied)
    #expect(try sessions(d, "new") == 1)
    // Held by the database (a backup file restored after Delete all): it syncs.
    let restored = try started(d, id: "restored", at: start)
    _ = try d.applyWatchWorkout(restored, now: start.addingTimeInterval(120))
    var later = restored
    later.finishedAt = start.addingTimeInterval(300)
    later.doneChangedAt = later.finishedAt
    #expect(try d.applyWatchWorkout(later, erasedAt: erasedAt, now: erasedAt.addingTimeInterval(180)) == .applied)
  }
}
