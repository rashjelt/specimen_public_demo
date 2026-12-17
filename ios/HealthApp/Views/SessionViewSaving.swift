// The workout screen's saves and its ways out (split from SessionView.swift
// to keep it short): each change saved at once, Done, ‹ Gym and Delete. A
// set the phone can't save (docs/audit-save-failures-plan.md step 1) shows
// red on its card and keeps its stored version; leaving with one, or after
// a save that failed, asks first (answer 2a).
import HealthCore
import HealthData
import SwiftUI

/// Done or ‹ Gym with a set not saved: which way out, and the question.
/// `toldFailed`: the question was "The last change isn't saved", so Leave
/// without it closes even if its save fails too (no trap on the screen).
struct LeaveAsk {
  let done: Bool
  let question: LeaveQuestion
  let toldFailed: Bool
}

extension WorkoutEditor {
  /// The rows as saved: refused ones keep their stored version
  /// (`saveSessionSets`), or with `dropRefused` (Leave without it) go.
  /// Returns whether the save went through.
  @discardableResult
  func save(finishedAt: String? = nil, now: Bool = false, dropRefused: Bool = false) -> Bool {
    let (sets, refused) = SessionSets.toSave(ids, rows, dropRefused: dropRefused)
    let seen = watchSeen((ids, rows))
    do {
      try session.saveSoon(now: now) {
        try $0.saveSessionSets(sessionId: screen.id, sets: sets, refused: refused, finishedAt: finishedAt, seen: seen)
      }
      error = nil
      unsaved = nil
      return true
    } catch {
      let text = "Couldn't keep the sets on this phone: \(error)"
      self.error = text
      unsaved = text
      return false
    }
  }

  func update(_ exerciseId: String, _ next: [SetRow]) {
    // A Watch change waiting for the focus to end: taken in now, so the
    // save doesn't drop this edit as older than the Watch's (13a).
    if let before = rows[exerciseId], let applied = screen.watch?.appliedAt, applied > takenAt {
      takeInFromWatch(now: true)
      rows[exerciseId] = WatchGym.keepEdits(takenIn: rows[exerciseId] ?? [], before: before, after: next)
    } else {
      rows[exerciseId] = next
    }
    save()
  }

  /// A refused set or a failed last save: what Done and ‹ Gym ask first.
  func leaveQuestion(done: Bool) -> LeaveAsk? {
    SessionSets.leaveQuestion(ids, rows, names: byId.mapValues(\.exercise.name), unsaved: unsaved)
      .map { LeaveAsk(done: done, question: $0, toldFailed: unsaved != nil) }
  }

  /// Leave without it: one more save without the refused rows, so their
  /// stored version goes too, then the way out as without the question. If
  /// that save fails the screen stays with its red line, and the next Done
  /// or ‹ Gym asks "The last change isn't saved" (a failure is never shown
  /// as saved).
  func leaveWithout(_ ask: LeaveAsk) {
    if ask.done {
      endWorkout(dropRefused: true, closeIfFailed: ask.toldFailed)
    } else {
      leaveNow(dropRefused: true, closeIfFailed: ask.toldFailed)
    }
  }

  func finish() {
    focused = false
    if let ask = leaveQuestion(done: true) { return leaving = ask }
    endWorkout()
  }

  /// A failed save keeps the screen with its red line (a failure is never
  /// shown as saved), unless the question already said so (`closeIfFailed`).
  func endWorkout(dropRefused: Bool = false, closeIfFailed: Bool = false) {
    finishing = true
    if isEmpty {
      // A Watch workout stays: the refused rows' stored versions go from it.
      if dropRefused && runningOnWatch && !save(now: true, dropRefused: true) && !closeIfFailed {
        finishing = false
        return
      }
      return runningOnWatch ? close() : delete()
    }
    // Done ends the session (its end time is kept); an older workout
    // edited keeps the end it had, and so does one of today that already
    // ended (`SessionSets.isFinished`, applied by `saveSessionSets`).
    let saved = save(finishedAt: live ? isoString(ms: epochMs(Date())) : nil, now: true, dropRefused: dropRefused)
    if !saved && !closeIfFailed {
      finishing = false
      return
    }
    // No template from a workout whose last save failed.
    if saved && screen.asksToSaveAsTemplate(now: Date()) { askTemplate = true } else { close() }
  }

  /// Done on a fresh workout without a template, Save as template: its
  /// exercises and working sets become a template, and it follows that.
  func saveAsTemplate(_ name: String) {
    do {
      _ = try session.write { try $0.saveWorkoutAsTemplate(sessionId: screen.id, name: name) }
      close()
    } catch {
      finishing = false
      self.error = "Couldn't save the template: \(error)"
    }
  }

  func leave() {
    focused = false
    if let ask = leaveQuestion(done: false) { return leaving = ask }
    leaveNow()
  }

  func leaveNow(dropRefused: Bool = false, closeIfFailed: Bool = false) {
    if dropRefused && !save(now: true, dropRefused: true) && !closeIfFailed { return }
    if isEmpty && !runningOnWatch { return delete() }
    Task { await session.afterSave() }
    close()
  }

  /// No set with a number that can be saved: a workout is never kept
  /// without one (2026-11-11).
  var isEmpty: Bool { SessionSets.toSave(ids, rows, dropRefused: true).sets.isEmpty }

  /// Delete (and an empty workout left): the screen closes at once, its
  /// opener (Gym or Recent sessions) deletes off the main thread (2026-11-26).
  func delete() {
    onDelete(screen.id)
    close()
  }

  /// The new list on the phone at once, saved in one transaction with its
  /// sets (as `save` saves them), an exercise made in the picker (`made`)
  /// and the template's change. If that fails, none of it is saved; an
  /// exercise made for it leaves the screen again (its sets couldn't be
  /// saved without it), any other change stays with the red line.
  func apply(_ plan: SessionSets.Plan, made: NewExercise? = nil, template: TemplateChange? = nil) {
    let before = (ids: ids, rows: rows)
    ids = plan.ids
    rows = plan.rowsByEx
    let (sets, refused) = SessionSets.toSave(plan.ids, plan.rowsByEx, dropRefused: false)
    let seen = watchSeen(plan)
    do {
      try session.write {
        try $0.changeSessionExercises(
          sessionId: screen.id, exerciseIds: plan.ids, sets: sets, refused: refused, seen: seen, made: made, template: template)
      }
      error = nil
      unsaved = nil
    } catch {
      if let made {
        (ids, rows) = before
        created[made.id] = nil
        self.error = "Couldn't add the exercise: \(error)"
        return
      }
      let text = "Couldn't keep the change to this workout's exercises: \(error)"
      self.error = text
      unsaved = text
    }
  }
}
