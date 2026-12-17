// The workout screen's Watch part (docs/watch-gym-plan.md step 2, the
// join): taking in the Watch's changes, its rows as the screen opens, and
// what a save tells the database the screen has shown. Split from
// SessionView.swift (2026-11-25) to keep that file short.
import HealthCore
import HealthData
import SwiftUI

extension WorkoutEditor {
  /// The Watch changed this workout: the screen takes in the merged rows
  /// (`WatchGym.takeIn`), after the field being typed in loses focus, or
  /// `now` when the user edits a row meanwhile.
  func takeInFromWatch(now: Bool = false) {
    guard let applied = screen.watch?.appliedAt, applied > takenAt else { return }
    if focused && !now {
      takeInWaiting = true
      return
    }
    takeInWaiting = false
    takenAt = applied
    // The Watch's rows: its saved sets and its empty rows by their ids.
    let saved = Dictionary(
      screen.library.compactMap { vm in
        WatchGym.screenRows(saved: vm.existingRows, planned: screen.watch?.planned[vm.id] ?? []).map { (vm.id, $0) }
      }, uniquingKeysWith: { a, _ in a })
    let next = WatchGym.takeIn(screen: (ids, rows), saved: (screen.exerciseIds, saved))
    ids = next.ids
    rows = next.rowsByEx
    for id in ids where rows[id]?.isEmpty ?? true { rows[id] = byId[id]?.initialRows() }
    seen.formUnion(saved.values.flatMap { $0.map(\.id) })
  }

  /// An exercise's rows as the screen opens: a Watch workout's own rows
  /// (`WatchGym.screenRows`), else the saved or planned ones.
  static func rows(_ vm: SessionExercise, _ watch: WatchSessionState?) -> [SetRow] {
    WatchGym.screenRows(saved: vm.existingRows, planned: watch?.planned[vm.id] ?? []) ?? vm.initialRows()
  }

  /// Still running on the Watch: never deleted here as empty.
  var runningOnWatch: Bool { screen.watch?.running == true }

  /// What a save tells the database this screen has shown (`plan`: the
  /// rows about to be on it): every id so far, the Watch change last taken
  /// in, and the rows on it now with or without numbers, so an empty Watch
  /// row removed here is marked removed (`stampWatchSave`).
  func watchSeen(_ plan: SessionSets.Plan) -> WatchSeen {
    let now = Set(plan.ids.flatMap { plan.rowsByEx[$0]?.map(\.id) ?? [] })
    seen.formUnion(now)
    return WatchSeen(ids: seen, takenAt: takenAt, onScreen: now)
  }
}
