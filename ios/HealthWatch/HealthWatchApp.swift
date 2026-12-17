// The Watch app's entry: one WatchModel for every screen, the recording
// attached to its hooks. Screens: Views/ (session B); the recording:
// WorkoutRun.swift (session C); the model's files and link: session A.
import SwiftUI

@main
struct HealthWatchApp: App {
  @State private var model: WatchModel
  @State private var run: WorkoutRun
  @Environment(\.scenePhase) private var phase

  init() {
    let demo = ProcessInfo.processInfo.environment[WatchDemo.variable]
    let model = demo.map(WatchDemo.model) ?? WatchModel()
    let run = WorkoutRun()
    run.attach(to: model)
    _model = State(initialValue: model)
    _run = State(initialValue: run)
  }

  var body: some Scene {
    WindowGroup {
      WatchRootView()
        .environment(model)
    }
    // A copy the phone answered "not ready" (its first screen, the demo) waits
    // for a change in reach or a new snapshot; neither comes when the phone
    // app merely opens (seen in the join, wave 3), so raising the wrist sends
    // again too. Harmless: the phone applies the same copy once more.
    // Also a workout left open ends here if its timer didn't fire (the app was suspended).
    .onChange(of: phase) { _, now in
      guard now == .active else { return }
      model.resend()
      run.checkForgotten()
    }
  }
}
