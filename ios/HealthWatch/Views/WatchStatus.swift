// The states every screen shares (step 2's failure paths, answer 10's
// wording): the red line of a failed save (a failure is never shown as
// saved), the recording that didn't start, and a workout's send state.
import HealthCore
import SwiftUI

/// "Couldn't save on the Watch: try again." while the last change failed.
struct SaveErrorLine: View {
  @Environment(WatchModel.self) private var model

  var body: some View {
    if let error = model.saveError {
      Text(error).font(.sm).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Apple Health didn't start recording (C's `setRecordingFailed`); logging goes on.
struct RecordingLine: View {
  @Environment(WatchModel.self) private var model

  var body: some View {
    if model.recordingFailed {
      Text("Apple Health isn't recording this workout. Sets still log as usual.")
        .font(.xs).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Start's grey lines (docs/audit-save-failures-plan.md step 5): a workout
/// in the Watch's file couldn't be read (7a), Apple Health didn't save
/// the last workout's recording (8a), the last workout was left open and
/// ended by itself (2026-12-09, 4a).
struct KeptLines: View {
  @Environment(WatchModel.self) private var model

  var body: some View {
    if model.keptUnreadable { grey("A workout on the Watch couldn't be read. Its file is kept.") }
    if model.recordingNotSaved { grey("Apple Health didn't save the last workout. Its sets are saved.") }
    if model.workoutAutoEnded {
      grey("The last workout ended by itself after \(Format.hoursMinutes(WatchGym.forgottenAfterMinutes)) untouched. Its sets are saved.")
    }
  }

  private func grey(_ text: String) -> some View {
    Text(text).font(.xs).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }
}

/// A workout's send state: nothing when sent, a grey line when not yet,
/// the phone's reason in red when refused.
struct SendStateLine: View {
  let state: SendState

  var body: some View {
    switch state {
    case .sent:
      EmptyView()
    case .notSent:
      Text("Not on the iPhone yet").font(.xs).foregroundStyle(.secondary)
    case .refused(let reason):
      Text("The iPhone couldn't save this workout: \(reason)")
        .font(.sm).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// A finished workout the phone hasn't taken: its name and day, its state,
/// and for a refused one Delete workout (11a: it stays until deleted here).
struct UnsentRow: View {
  @Environment(WatchModel.self) private var model
  let workout: WatchWorkout
  @State private var confirmDelete = false

  var body: some View {
    let state = model.sendState(workout.id)
    VStack(alignment: .leading, spacing: WatchTheme.lineGap) {
      Text(title).font(.sm.weight(.medium))
      SendStateLine(state: state)
      if case .refused = state {
        Button("Delete workout") { confirmDelete = true }.buttonStyle(WatchLink(destructive: true))
      }
    }
    .padding(.vertical, WatchTheme.gap)
    .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Delete workout", role: .destructive) { model.deleteWorkout(workout.id) }
    } message: {
      Text("Its sets are deleted too.")
    }
  }

  private var title: String {
    let name = workout.templateId.flatMap { id in model.snapshot?.templates.first { $0.id == id }?.name } ?? "Workout"
    return "\(name), \(Format.shortDate(workout.startedAt))"
  }
}
