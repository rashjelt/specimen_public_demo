// The running workout's list (the drawing's workout list): each exercise
// with its logged / planned sets, a tap opens its sets; + Add exercise (14a:
// in template workouts too); Finish as the one accent fill and Delete workout,
// each asked first. The exercise list for + Add exercise is here too.
import HealthCore
import SwiftUI

enum WorkoutQuestion { case done, delete }

struct WorkoutListView: View {
  @Environment(WatchModel.self) private var model
  @State private var confirm: WorkoutQuestion?

  init(confirm: WorkoutQuestion? = nil) {
    _confirm = State(initialValue: confirm)
  }

  var body: some View {
    if let w = model.workout {
      let logged = SessionSets.doneCount(w.sets.map(\.row))
      WatchList(title: name(w)) {
        SaveErrorLine().textRow()
        RestOverLine().textRow()
        if case .refused = model.sendState(w.id) { SendStateLine(state: model.sendState(w.id)).textRow() }
        RecordingLine().textRow()
        ForEach(w.exerciseIds, id: \.self) { id in
          let rows = model.rows(id)
          NavigationLink(value: WatchRoute.sets(id, nil)) {
            HStack {
              Text(model.exercise(id)?.name ?? "").font(.base).lineLimit(2)
              Spacer(minLength: WatchTheme.gap)
              Text("\(SessionSets.doneCount(rows))/\(rows.count)").font(.sm).monospacedDigit().foregroundStyle(.secondary)
            }
            .frame(minHeight: WatchTheme.tap)
          }
          .surfaceRow()
        }
        NavigationLink(value: WatchRoute.add) { Text("+ Add exercise").dashedLook() }.buttonRow()
        Button("Finish") { confirm = .done }.buttonStyle(WatchFill()).buttonRow()
        Button("Delete workout") { confirm = .delete }.buttonStyle(WatchLink(destructive: true)).bareRow()
        if model.sendState(w.id) == .notSent { SendStateLine(state: .notSent).textRow() }
      }
      .confirmationDialog("Finish this workout?", isPresented: asking(.done), titleVisibility: .visible) {
        Button("Finish") { model.finish() }
      } message: {
        Text(logged == 0 ? "Nothing is logged, so it isn't kept." : "\(logged) of \(w.sets.count) sets logged.")
      }
      .confirmationDialog("Delete this workout?", isPresented: asking(.delete), titleVisibility: .visible) {
        Button("Delete workout", role: .destructive) { model.deleteWorkout(w.id) }
      } message: {
        Text("Its sets are deleted too.")
      }
    }
  }

  private func name(_ w: WatchWorkout) -> String {
    w.templateId.flatMap { id in model.snapshot?.templates.first { $0.id == id }?.name } ?? "Workout"
  }

  private func asking(_ q: WorkoutQuestion) -> Binding<Bool> {
    Binding(get: { confirm == q }, set: { if !$0 { confirm = nil } })
  }
}

/// + Add exercise: + New exercise first (2a), then every exercise not in the
/// workout (made ones too), in the phone picker's order; a tap adds it and
/// opens its first set.
struct AddExerciseView: View {
  @Environment(WatchModel.self) private var model
  let added: (String) -> Void
  let makeNew: () -> Void

  var body: some View {
    let choices = model.addChoices
    WatchList {
      SaveErrorLine().textRow()
      Button("+ New exercise", action: makeNew).buttonStyle(WatchDashed()).buttonRow()
      if choices.isEmpty {
        Text("Every exercise is in this workout.").font(.sm).foregroundStyle(.secondary).textRow()
      }
      ForEach(choices) { ex in
        Button {
          model.addExercise(ex.id)
          if model.workout?.exerciseIds.contains(ex.id) == true { added(ex.id) }
        } label: {
          Text(ex.name).font(.base).lineLimit(2).frame(maxWidth: .infinity, minHeight: WatchTheme.tap, alignment: .leading)
        }
        .surfaceRow()
      }
    }
    .watchTopBar("Add exercise")
  }
}
