// One exercise in a workout (step 3, moved out of SessionView.swift on
// 2026-11-12): its set rows, last time's numbers, the note and the rest
// time (the progression hint was removed 2026-11-12), with + Set, Note and Rest in the bottom row.
import HealthCore
import HealthData
import SwiftUI

/// One exercise: tap the name to change it; the note; the set rows (×,
/// weight, reps, RIR when on, ✓; × on the only set removes the exercise,
/// after asking); + Set, Note and Rest, the rest's −/+ under them.
struct ExerciseCard: View {
  @Environment(\.onAccent) private var onAccent
  let session: UserSession
  let vm: SessionExercise
  /// Settings → Train → Show RIR: off, no RIR column, and ✓ fills none.
  let showRir: Bool
  /// An older workout edited: a ✓ gets no time (`SessionSets.isLive`).
  let live: Bool
  @Binding var rows: [SetRow]
  /// The workout's sets the phone can't save, by row id (answer 1a): the
  /// box's number red and a red line under this exercise's sets.
  let refused: [String: SetRefusal]
  var focused: FocusState<Bool>.Binding
  let onSetDone: (Int, Bool) -> Void
  let onChangeExercise: () -> Void
  /// × on the exercise's only set: the workout asks before it goes.
  let onRemoveExercise: () -> Void

  @State private var rest: Int
  @State private var savedRest: Int
  @State private var note: String
  @State private var savedNote: String?
  @State private var editing: Editing?
  @State private var settingsError = false

  enum Editing { case rest, note }

  init(
    session: UserSession, vm: SessionExercise, showRir: Bool, live: Bool, rows: Binding<[SetRow]>,
    refused: [String: SetRefusal], focused: FocusState<Bool>.Binding, onSetDone: @escaping (Int, Bool) -> Void,
    onChangeExercise: @escaping () -> Void, onRemoveExercise: @escaping () -> Void
  ) {
    self.session = session
    self.vm = vm
    self.showRir = showRir
    self.live = live
    _rows = rows
    self.refused = refused
    self.focused = focused
    self.onSetDone = onSetDone
    self.onChangeExercise = onChangeExercise
    self.onRemoveExercise = onRemoveExercise
    _rest = State(initialValue: vm.exercise.restSeconds)
    _savedRest = State(initialValue: vm.exercise.restSeconds)
    _note = State(initialValue: vm.exercise.note ?? "")
    _savedNote = State(initialValue: vm.exercise.note)
  }

  private var prevWorking: [LastSet] { vm.previousWorking }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Button(action: onChangeExercise) {
        Text(vm.exercise.name).font(.lg.weight(.semibold)).multilineTextAlignment(.leading).foregroundStyle(.primary)
      }
      .accessibilityLabel("Change \(vm.exercise.name)")
      if settingsError {
        Text("Couldn't save the rest time or note: try again.").font(.sm).foregroundStyle(.red)
      }
      if editing == .note {
        noteEditor
      } else if let shown = RestTimer.cleanNote(note) {
        Button { open(.note) } label: {
          Text(shown).font(.sm).foregroundStyle(.secondary).multilineTextAlignment(.leading)
        }
        .accessibilityLabel("Edit note")
      }
      setRows
      let lines = SessionSets.refusedLines(rows, refused)
      if !lines.isEmpty {
        Text(lines.joined(separator: "\n")).font(.sm).foregroundStyle(.red)
          .padding(.horizontal, Self.rowInset)
      }
      // Three equal chips spanning exactly the weight box to the ✓ box
      // (2026-11-13), so they line up with the set rows above.
      HStack(spacing: Self.gap) {
        Button { rows.append(SessionSets.emptyRow()) } label: { Text("+ Set").frame(maxWidth: .infinity) }
          .buttonStyle(.chip)
        Button { open(.note) } label: { Text("Note").frame(maxWidth: .infinity) }.buttonStyle(.chip)
        Button { open(.rest) } label: { Text("Rest \(RestTimer.mmss(rest))").frame(maxWidth: .infinity) }
          .buttonStyle(.chip).monospacedDigit()
          .accessibilityLabel("Rest time \(RestTimer.mmss(rest))")
      }
      .lineLimit(1)
      .padding(.leading, Self.rowInset + Self.removeWidth + Self.gap)
      .padding(.trailing, Self.rowInset)
      if editing == .rest { restStepper }
    }
    .padding(16)
    .cardBackground()
    .task(id: rest) {
      // Rest −/+ taps save shortly after the last one.
      guard rest != savedRest else { return }
      try? await Task.sleep(for: .milliseconds(700))
      guard !Task.isCancelled else { return }
      savedRest = rest
      saveSettings(ExerciseSettingsPatch(restSeconds: rest))
    }
  }

  private var restStepper: some View {
    HStack {
      Text("Rest after each set").font(.sm).foregroundStyle(.secondary)
      Spacer()
      Button("−") { rest = RestTimer.stepRest(rest, -RestTimer.step) }
        .buttonStyle(.round).accessibilityLabel("Less rest")
      Text(RestTimer.mmss(rest)).font(.lg.weight(.semibold)).monospacedDigit().frame(width: 56)
      Button("+") { rest = RestTimer.stepRest(rest, RestTimer.step) }
        .buttonStyle(.round).accessibilityLabel("More rest")
    }
    .padding(12)
    .chipBackground(radius: 12)
  }

  private var noteEditor: some View {
    VStack(alignment: .trailing, spacing: 6) {
      TextField("Note, e.g. seat 4, 7 = 70 kg", text: $note, axis: .vertical)
        .lineLimit(2...6)
        .focused(focused)
        .onChange(of: note) { _, v in
          if v.utf16.count > RestTimer.noteMax { note = String(decoding: Array(v.utf16.prefix(RestTimer.noteMax)), as: UTF16.self) }
        }
        .padding(10)
        .chipBackground(radius: 10)
      Button("Done") {
        saveNote()
        editing = nil
      }
      .font(.sm.weight(.medium))
    }
  }

  /// The set row's layout, shared by the column titles and the bottom row:
  /// the row's inset (its done tint), × on the left, the gap between boxes.
  private static let rowInset: CGFloat = 4
  private static let removeWidth: CGFloat = 36
  private static let gap: CGFloat = 8

  private var setRows: some View {
    // Each row's grey numbers: last time's set, else the set above (warm-ups none).
    let hints = SessionSets.hints(rows, last: prevWorking)
    return VStack(spacing: 6) {
      // × on the left and ✓ alone at the trailing edge (2026-11-13), so ✓
      // is easier to reach.
      HStack(spacing: Self.gap) {
        Color.clear.frame(width: Self.removeWidth, height: 1)
        Text(vm.exercise.isDumbbell ? "Weight (per DB)" : "Weight").frame(maxWidth: .infinity)
        Text("Reps").frame(maxWidth: .infinity)
        if showRir { Text("RIR").frame(width: 48) }
        Color.clear.frame(width: 44, height: 1)
      }
      .font(.xs)
      .foregroundStyle(.secondary)
      .padding(.horizontal, Self.rowInset)
      ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
        let hint = hints.indices.contains(i) ? hints[i] : nil
        let empty = r.reps.trimmingCharacters(in: .whitespaces).isEmpty && r.weight.trimmingCharacters(in: .whitespaces).isEmpty
        // A refused set can't be ticked: it wouldn't be saved as done.
        let cantTick = !r.done && ((empty && !(hint?.hasNumbers ?? false)) || refused[r.id] != nil)
        HStack(spacing: Self.gap) {
          Button {
            // The only set: the exercise goes, after asking (onRemoveExercise).
            if rows.count == 1 { onRemoveExercise() } else { rows.remove(at: i) }
          } label: {
            // A box like ✓'s (2026-11-16): a bigger target, the same look as the row's other boxes.
            Image(systemName: "xmark").font(.sm.weight(.semibold)).foregroundStyle(.secondary)
              .frame(width: Self.removeWidth, height: 40)
              .chipBackground(radius: 12)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(rows.count == 1 ? "Delete \(vm.exercise.name)" : "Remove set \(i + 1)")
          let bad = refused[r.id]
          field(
            hint?.weightKg.map(SessionSets.weightText) ?? "", text: binding(i, \.weight), keyboard: .decimalPad,
            refused: bad?.field == .kg ? bad : nil
          )
          .accessibilityLabel("Set \(i + 1) weight")
          field(hint?.reps.map(jsString) ?? "", text: binding(i, \.reps), keyboard: .numberPad, refused: bad?.field == .reps ? bad : nil)
            .accessibilityLabel("Set \(i + 1) reps")
          if showRir {
            // Last time's RIR for this set, else 2; warm-ups get none.
            field(hint.map { String($0.rir) } ?? "", text: binding(i, \.rir), keyboard: .numberPad, refused: bad?.field == .rir ? bad : nil)
              .frame(width: 48)
              .accessibilityLabel("Set \(i + 1) RIR")
          }
          Button {
            toggle(i, hint: hint)
          } label: {
            Text("✓").font(.lg.weight(.bold)).frame(width: 44, height: 40)
              .foregroundStyle(r.done ? AnyShapeStyle(onAccent) : AnyShapeStyle(.secondary))
              .background(r.done ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.background), in: RoundedRectangle(cornerRadius: 12))
          }
          .buttonStyle(.plain)
          .disabled(cantTick)
          .opacity(cantTick ? 0.3 : 1)
          .accessibilityLabel(r.done ? "Set \(i + 1) done, tap to undo" : "Log set \(i + 1)")
        }
        .padding(.horizontal, Self.rowInset)
        .padding(.vertical, 2)
        .background(r.done ? AnyShapeStyle(.tint.opacity(0.1)) : AnyShapeStyle(Color.clear), in: RoundedRectangle(cornerRadius: 12))
        .foregroundStyle(r.isWarmup ? .secondary : .primary)
      }
    }
  }

  private func binding(_ i: Int, _ key: WritableKeyPath<SetRow, String>) -> Binding<String> {
    Binding(
      get: { rows.indices.contains(i) ? rows[i][keyPath: key] : "" },
      set: { v in
        guard rows.indices.contains(i) else { return }
        rows[i][keyPath: key] = v
      })
  }

  /// `refused`: this box's number can't be saved, red, and VoiceOver says why.
  private func field(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType, refused: SetRefusal?) -> some View {
    TextField(placeholder, text: text)
      .foregroundStyle(refused != nil ? AnyShapeStyle(Color.red) : AnyShapeStyle(.foreground))
      .accessibilityHint(refused.map { "Not saved: \($0.message)." } ?? "")
      .keyboardType(keyboard)
      .focused(focused)
      .multilineTextAlignment(.center)
      .monospacedDigit()
      .padding(.vertical, 9)
      .frame(maxWidth: .infinity)
      .chipBackground(radius: 12)
  }

  private func toggle(_ i: Int, hint: SetHint?) {
    let at = live ? isoString(ms: epochMs(Date())) : nil
    guard let next = SessionSets.toggleDone(rows[i], hint: hint, at: at, withRir: showRir) else { return }
    let wasLast = SessionSets.isLastSet(rows, i)
    rows[i] = next
    if next.done { onSetDone(rest, wasLast) }
  }

  private func open(_ what: Editing) {
    if editing == .note { saveNote() }
    editing = editing == what ? nil : what
  }

  private func saveNote() {
    let next = RestTimer.cleanNote(note)
    guard next != savedNote else { return }
    savedNote = next
    saveSettings(ExerciseSettingsPatch(note: .some(next)))
  }

  private func saveSettings(_ patch: ExerciseSettingsPatch) {
    do {
      try session.write { try $0.updateExerciseSettings(exerciseId: vm.id, patch: patch) }
      settingsError = false
    } catch {
      settingsError = true
    }
  }
}
