// The Watch app's screens (docs/watch-gym-plan.md step 3; DESIGN.md "Apple
// Watch"): Start, or the running workout's list; a set's screen pushed from
// it; rest over everything while it runs. The entry shows `WatchRootView`.
import HealthCore
import SwiftUI

/// A pushed screen: an exercise's sets (at a set, or its next one), + Add
/// exercise, + New exercise and its Muscles.
enum WatchRoute: Hashable {
  case sets(String, Int?)
  case add
  case newExercise
  case muscles
}

struct WatchRootView: View {
  @Environment(WatchModel.self) private var model
  @State private var path = WatchDemo.opening.path
  /// + New exercise's draft, shared by its screen and its Muscles screen.
  @State private var newDraft = WatchDemo.opening.newDraft

  var body: some View {
    let accent = model.snapshot?.accent
    ZStack {
      NavigationStack(path: $path) {
        Group {
          if model.workout != nil {
            WorkoutListView(confirm: WatchDemo.opening.confirm)
          } else if model.snapshot != nil {
            StartView()
          } else {
            NoSnapshotView()
          }
        }
        .navigationDestination(for: WatchRoute.self) { route in
          switch route {
          case .sets(let exerciseId, let index):
            LoggingView(exerciseId: exerciseId, index: index)
          case .add:
            AddExerciseView(added: { path = [.sets($0, nil)] }) {
              newDraft = NewExerciseDraft()
              path.append(.newExercise)
            }
          case .newExercise:
            NewExerciseView(draft: $newDraft) { path = [.sets($0, nil)] }
          case .muscles:
            NewExerciseMusclesView(draft: $newDraft)
          }
        }
      }
      if model.restEndsAt != nil {
        RestView()
      }
    }
    .tint(WatchTheme.accent(accent))
    .environment(\.onAccent, WatchTheme.onAccent(accent))
    .environment(\.watchBack) { if !path.isEmpty { path.removeLast() } }
    .dynamicTypeSize(.large)
    .hidesSystemClock()
    .onChange(of: model.workout?.id) { old, new in
      // Start opens the first set (an empty workout: + Add exercise); the
      // workout's end, here or from the phone, goes back to Start.
      guard old == nil, new != nil else {
        if new == nil { path = [] }
        return
      }
      path = model.nextSet(current: nil).map { [.sets($0.exerciseId, $0.index)] } ?? [.add]
    }
  }
}

/// No snapshot yet: what to do next.
struct NoSnapshotView: View {
  var body: some View {
    WatchList(title: "Gym") {
      VStack(spacing: WatchTheme.gap) {
        Text("Open the app on your iPhone once").font(.base.weight(.semibold))
        Text("It sends your templates and exercises to the Watch.").font(.sm).foregroundStyle(.secondary)
      }
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .textRow()
    }
  }
}
