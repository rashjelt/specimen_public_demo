// + New exercise (docs/watch-new-exercise-plan.md, answers 1c and 4 m1): a
// name typed or dictated, the muscles (the name's guess until changed, each
// one's share stepped on its own screen) and the equipment; Add makes it
// and opens its first set. The phone adds it to the exercises when the
// workout arrives.
import HealthCore
import SwiftUI

/// What + New exercise is making, kept by the root across its two screens.
struct NewExerciseDraft: Equatable {
  var id = UUID().uuidString.lowercased()
  var name = ""
  /// nil: the name's guess, which follows the name as it changes.
  var picked: ExerciseMuscles?
  var equipment = WatchGym.newExerciseEquipment

  var muscles: ExerciseMuscles { picked ?? Muscles.guess(name) }

  /// nil until the name passes the phone's rule.
  var exercise: WatchNewExercise? {
    ExerciseName.clean(name).map { WatchNewExercise(id: id, name: $0, muscles: muscles, equipment: equipment) }
  }
}

struct NewExerciseView: View {
  @Environment(WatchModel.self) private var model
  @Binding var draft: NewExerciseDraft
  let added: (String) -> Void

  var body: some View {
    // Before a name the guess is an unknown name's (Back): the Muscles row
    // waits for the name, so it never opens on a muscle nobody chose.
    let named = draft.exercise != nil
    WatchList {
      // The system's own field platter alone, not on a row's surface too
      // (watchOS draws it whatever the text field style).
      TextField("Exercise name", text: $draft.name).font(.base).bareRow()
      NavigationLink(value: WatchRoute.muscles) {
        VStack(alignment: .leading, spacing: WatchTheme.lineGap) {
          Text("Muscles").font(.base)
          Text(draft.picked == nil && !named ? "Guessed from the name" : Muscles.text(draft.muscles))
            .font(.sm).foregroundStyle(.secondary).lineLimit(3)
        }
        .padding(.vertical, WatchTheme.gap)
        .frame(maxWidth: .infinity, minHeight: WatchTheme.tap, alignment: .leading)
      }
      .disabled(!named && draft.picked == nil)
      .surfaceRow()
      Text("Equipment").font(.sm).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader).textRow()
      ForEach(WatchGym.newExerciseEquipmentOrder, id: \.self) { e in
        Button {
          draft.equipment = e
        } label: {
          Text(e).font(.base).frame(maxWidth: .infinity, minHeight: WatchTheme.tap, alignment: .leading)
        }
        .surfaceRow(chosen: draft.equipment == e)
        .accessibilityAddTraits(draft.equipment == e ? .isSelected : [])
      }
      // Next to Add, the one save here, so a failed save shows where it was tapped.
      SaveErrorLine().textRow()
      Button("Add") {
        guard let e = draft.exercise, model.makeExercise(e) else { return }
        added(e.id)
      }
      .buttonStyle(WatchFill())
      .disabled(draft.exercise == nil)
      .buttonRow()
    }
    .watchTopBar("New exercise")
  }
}

/// The new exercise's muscles: each row's share on the right; a tap steps
/// it – → 1 → ¾ → ½ → ¼ → – (the last muscle at 1 stays, as on the phone).
struct NewExerciseMusclesView: View {
  @Binding var draft: NewExerciseDraft

  var body: some View {
    let muscles = draft.muscles
    WatchList {
      Text("Tap to change a muscle's share of each set.").font(.sm).foregroundStyle(.secondary).textRow()
      ForEach(Muscles.all, id: \.self) { m in
        let level = muscles.level(m)
        Button {
          draft.picked = muscles.stepping(m)
        } label: {
          HStack {
            Text(m).font(.base).foregroundStyle(level == nil ? .secondary : .primary)
            Spacer(minLength: WatchTheme.gap)
            Text(level.map(Muscles.fraction) ?? "–").font(.sm).monospacedDigit()
              .foregroundStyle(level == nil ? .secondary : .primary)
              .accessibilityHidden(true)
          }
          .frame(minHeight: WatchTheme.tap)
        }
        .surfaceRow(chosen: level == Muscles.fullShare)
        .accessibilityValue(level.map { "\(Muscles.fraction($0)) set" } ?? "not trained")
      }
    }
    .watchTopBar("Muscles")
  }
}
