// Made-up data for the Watch on a Simulator, chosen by the launch variable
// HEALTH_WATCH_DEMO (`SIMCTL_CHILD_HEALTH_WATCH_DEMO=<state>[/<screen>]`
// with `xcrun simctl launch`). States: templates (a snapshot, no workout),
// empty (no snapshot yet), running (a workout half done, rest running),
// restover (rest ran out 40 s ago), workout (the same workout, no rest),
// emptyworkout (Start empty workout, nothing added), notsent (a finished
// workout the phone hasn't taken), refused (one the phone refused),
// savefailed (a running workout whose next save fails), restoverfailed
// (rest over and the next save failed, the set screen's tallest case),
// norir (workout with Show RIR off), recordingfailed (Apple Health didn't
// start), notsaved (Start after Apple Health didn't save the last
// workout), autoended (Start after the last workout was left open and
// ended by itself), firsttime (Lower A, Dumbbell Curl done the first time: its first
// set logged). The screen after "/" opens one screen or
// question, since a Watch Simulator can't be tapped from the command line:
// sets (Bench Press's next set), logged (its first set, logged), row (Barbell
// Row's first set), curl (Dumbbell Curl's next set), add (+ Add exercise),
// done and delete (their questions), end (lists scrolled to their end),
// addend (+ Add exercise at its end), setsend (Bench Press's set scrolled to
// its end), new (+ New exercise, nothing typed), newfilled and newend (Hip
// thrust typed, its muscles picked; newend at Add), muscles and musclesend
// (its Muscles, at the top and the end).
// Never used without the variable.
import Foundation
import HealthCore

enum WatchDemo {
  static let variable = "HEALTH_WATCH_DEMO"

  /// What the screens open on: a pushed screen, or a question shown.
  struct Opening {
    var path: [WatchRoute] = []
    var confirm: WorkoutQuestion?
    /// Lists open scrolled to their end.
    var atEnd = false
    /// + New exercise's screens open with this draft.
    var newDraft = NewExerciseDraft()
  }

  /// A name typed and two muscles picked: Hip thrust, Glutes and ¼ Hamstrings, a barbell.
  static let hipThrust = NewExerciseDraft(
    name: "Hip thrust", picked: ExerciseMuscles(primary: "Glutes", secondary: ["Hamstrings"], shares: ["Hamstrings": 0.25]),
    equipment: "Barbell")

  /// Debug builds only: a Release build always opens on Start.
  static let opening: Opening = {
    #if DEBUG
      guard let value = ProcessInfo.processInfo.environment[variable], let slash = value.firstIndex(of: "/") else {
        return Opening()
      }
      return opening(value[value.index(after: slash)...])
    #else
      return Opening()
    #endif
  }()

  private static func opening(_ screen: Substring) -> Opening {
    switch screen {
    case "end": return Opening(atEnd: true)
    case "addend": return Opening(path: [.add], atEnd: true)
    case "setsend": return Opening(path: [.sets("bench", nil)], atEnd: true)
    case "sets": return Opening(path: [.sets("bench", nil)])
    case "logged": return Opening(path: [.sets("bench", 0)])
    case "row": return Opening(path: [.sets("row", nil)])
    case "curl": return Opening(path: [.sets("curl", nil)])
    case "add": return Opening(path: [.add])
    case "new": return Opening(path: [.add, .newExercise])
    case "newfilled": return Opening(path: [.add, .newExercise], newDraft: hipThrust)
    case "newend": return Opening(path: [.add, .newExercise], atEnd: true, newDraft: hipThrust)
    case "muscles": return Opening(path: [.add, .newExercise, .muscles], newDraft: hipThrust)
    case "musclesend": return Opening(path: [.add, .newExercise, .muscles], atEnd: true, newDraft: hipThrust)
    case "done": return Opening(confirm: .done)
    case "delete": return Opening(confirm: .delete)
    default: return Opening()
    }
  }

  static func model(_ value: String) -> WatchModel {
    let now = Date()
    let state = value.split(separator: "/").first.map(String.init) ?? value
    switch state {
    case "empty":
      return WatchModel()
    case "running", "restover":
      let w = running(now)
      // Rest over: the set logged 190 s ago, so Bench Press's 150 s ran out 40 s ago.
      let at = now.addingTimeInterval(-190)
      let clock: () -> Date = state == "restover" ? { at } : Date.init
      let m = WatchModel(snapshot: snapshot(now), workout: w, sendStates: [w.id: .sent], now: clock)
      m.logSet(SetPlace(exerciseId: "bench", index: 1), draft: SetDraft(kg: 82.5, reps: 5))
      return m
    case "restoverfailed":
      let w = running(now)
      let at = now.addingTimeInterval(-190)
      let m = WatchModel(snapshot: snapshot(now), workout: w, sendStates: [w.id: .sent], now: { at })
      m.logSet(SetPlace(exerciseId: "bench", index: 1), draft: SetDraft(kg: 82.5, reps: 5))
      m.failSaves = true
      m.logSet(SetPlace(exerciseId: "bench", index: 2), draft: SetDraft(kg: 82.5, reps: 4))
      return m
    case "workout", "norir":
      let w = running(now)
      return WatchModel(snapshot: snapshot(now, showRir: state == "workout"), workout: w, sendStates: [w.id: .notSent])
    case "emptyworkout":
      let snap = snapshot(now)
      let w = WatchGym.start(id: "demo-empty", template: nil, snapshot: snap, at: now.addingTimeInterval(-60))
      return WatchModel(snapshot: snap, workout: w, sendStates: [w.id: .sent])
    case "notsent":
      let done = WatchGym.finish(running(now.addingTimeInterval(-3 * 86_400)), at: now.addingTimeInterval(-3 * 86_400 + 3600))
      return WatchModel(snapshot: snapshot(now), unsent: [done], sendStates: [done.id: .notSent])
    case "refused":
      let done = WatchGym.finish(running(now.addingTimeInterval(-86_400)), at: now.addingTimeInterval(-86_400 + 3600))
      return WatchModel(
        snapshot: snapshot(now), unsent: [done], sendStates: [done.id: .refused("a set's numbers are out of range.")])
    case "savefailed":
      let m = WatchModel(snapshot: snapshot(now), workout: running(now))
      m.failSaves = true
      m.logSet(SetPlace(exerciseId: "bench", index: 1), draft: SetDraft(kg: 82.5, reps: 5))
      return m
    case "firsttime":
      // Logged straight on the workout, so no rest covers the next set.
      let snap = snapshot(now)
      let start = now.addingTimeInterval(-20 * 60)
      let w = WatchGym.start(id: "demo-first", template: snap.templates[1], snapshot: snap, at: start)
      let logged =
        WatchGym.logSet(
          w, SetPlace(exerciseId: "curl", index: 0), draft: SetDraft(kg: 12, reps: 10, rir: 2), hint: nil, showRir: true,
          at: start.addingTimeInterval(5 * 60)) ?? w
      return WatchModel(snapshot: snap, workout: logged, sendStates: [logged.id: .sent])
    case "notsaved":
      let m = WatchModel(snapshot: snapshot(now))
      m.recordingNotSaved = true
      return m
    case "autoended":
      let m = WatchModel(snapshot: snapshot(now))
      m.workoutAutoEnded = true
      return m
    case "recordingfailed":
      let w = running(now)
      let m = WatchModel(snapshot: snapshot(now), workout: w, sendStates: [w.id: .sent])
      m.setRecordingFailed(true)
      return m
    default:
      return WatchModel(snapshot: snapshot(now))
    }
  }

  static func exercise(_ id: String, _ name: String, step: Double, rest: Int, last: [(Double, Double)], dumbbell: Bool = false)
    -> WatchExercise
  {
    WatchExercise(
      id: id, name: name, isDumbbell: dumbbell, incrementKg: step, restSeconds: rest,
      lastSets: last.map { LastSet(reps: $0.0, weightKg: $0.1, rir: 2) },
      lastAt: last.isEmpty ? nil : Date().addingTimeInterval(-4 * 86_400))
  }

  static func snapshot(_ now: Date, showRir: Bool = true) -> WatchGymSnapshot {
    let exercises = [
      exercise("bench", "Bench Press", step: 2.5, rest: 150, last: [(5, 80), (5, 80), (4, 80)]),
      exercise("row", "Barbell Row", step: 2.5, rest: 120, last: [(8, 60), (8, 60), (7, 60)]),
      exercise("ohp", "Overhead Press", step: 2.5, rest: 120, last: [(6, 45), (5, 45)]),
      exercise("pulldown", "Lat Pulldown", step: 0, rest: 90, last: [(10, 55), (9, 55)]),
      exercise("squat", "Squat", step: 2.5, rest: 180, last: [(5, 100), (5, 100), (5, 100)]),
      exercise("curl", "Dumbbell Curl", step: 1, rest: 60, last: [], dumbbell: true),
      exercise("rdl", "Romanian Deadlift", step: 2.5, rest: 150, last: [(8, 90), (8, 90)]),
      exercise("dips", "Dips", step: 0, rest: 90, last: [(10, 0)]),
    ]
    func t(_ id: String, _ name: String, _ rows: [(String, Int)], daysAgo: Double? = nil) -> WatchTemplate {
      WatchTemplate(
        id: id, name: name, rows: rows.map { WatchTemplateRow(exerciseId: $0.0, targetSets: $0.1) },
        lastUsedAt: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) })
    }
    return WatchGymSnapshot(
      templates: [
        t("upper", "Upper A", [("bench", 3), ("row", 3), ("ohp", 2), ("pulldown", 2)], daysAgo: 4),
        t("lower", "Lower A", [("squat", 3), ("curl", 3)], daysAgo: 6),
        t("full", "Full body", [("squat", 2), ("bench", 2), ("row", 2)]),
      ],
      exercises: exercises, showRir: showRir, restAfterLastSet: false, accent: Accent.defaultDark, madeAt: now)
  }

  /// Upper A started 20 minutes before `at`, the first bench set logged.
  static func running(_ at: Date) -> WatchWorkout {
    let snap = snapshot(at)
    let start = at.addingTimeInterval(-20 * 60)
    let w = WatchGym.start(id: "demo-\(Int(at.timeIntervalSince1970))", template: snap.templates[0], snapshot: snap, at: start)
    return WatchGym.logSet(
      w, SetPlace(exerciseId: "bench", index: 0), draft: SetDraft(kg: 80, reps: 5, rir: 2), hint: nil, showRir: true,
      at: start.addingTimeInterval(5 * 60)) ?? w
  }
}
