// An exercise's own edits, on its page under the history (2026-11-24; the
// Edit sheet before had no muscles): its equipment and muscles, each saved
// at once, and Delete exercise while it has no logged sets. No name field
// (the title has it); new equipment renames it.
import HealthCore
import HealthData
import SwiftUI

struct ExerciseEditCards: View {
  let session: UserSession
  let exercise: TrainExercise
  let canDelete: Bool
  let onDeleted: () -> Void

  @State private var equipment: String
  @State private var muscles: ExerciseMuscles
  /// What the phone has stored: a refused change goes back to these.
  @State private var savedName: String
  @State private var savedEquipment: String
  @State private var confirmDelete = false
  @State private var error: String?

  init(session: UserSession, exercise: TrainExercise, canDelete: Bool, onDeleted: @escaping () -> Void) {
    self.session = session
    self.exercise = exercise
    self.canDelete = canDelete
    self.onDeleted = onDeleted
    _savedName = State(initialValue: exercise.name)
    // An equipment the app no longer lists still shows as itself.
    _equipment = State(initialValue: exercise.equipment)
    _savedEquipment = State(initialValue: exercise.equipment)
    _muscles = State(initialValue: exercise.muscles)
  }

  var body: some View {
    Section {
      Picker("Equipment", selection: $equipment) {
        ForEach(choices, id: \.self) { Text($0) }
      }
      .onChange(of: equipment) { old, new in reEquip(from: old, to: new) }
      MusclesRow(value: muscles) { next in
        let before = muscles
        muscles = next
        // Not saved: the row shows what is stored, with the error.
        if !run({ try $0.updateExerciseMuscles(exerciseId: exercise.id, primary: next.primary, secondary: next.secondary, shares: next.shares) }) {
          muscles = before
        }
      }
      if let error { Text(error).font(.sm).foregroundStyle(.red) }
    }
    .onChange(of: exercise) { _, e in follow(e) }
    if canDelete {
      Section {
        Button("Delete exercise", role: .destructive) { confirmDelete = true }
      }
      .confirmationDialog("Delete \(exercise.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
        Button("Delete exercise", role: .destructive, action: delete)
      } message: {
        Text("It has no logged sets. It comes off every template it's on.")
      }
    }
  }

  private var choices: [String] {
    Equipment.all.contains(exercise.equipment) ? Equipment.all : Equipment.all + [exercise.equipment]
  }

  /// A change saved elsewhere (a template's editor, another device).
  private func follow(_ e: TrainExercise) {
    savedName = e.name
    savedEquipment = e.equipment
    equipment = e.equipment
    muscles = e.muscles
  }

  /// The name follows the equipment (Bicep Curl (Dumbbell) → (Cable)); both
  /// are saved together. Refused (that name is taken): both go back.
  private func reEquip(from old: String, to new: String) {
    guard new != savedEquipment else { return }
    let next = ExerciseCatalog.renamed(savedName, from: old, to: new).trimmingCharacters(in: .whitespacesAndNewlines)
    if run({ try $0.updateExercise(id: exercise.id, name: next, equipment: new) }) {
      (savedName, savedEquipment) = (next, new)
    } else {
      equipment = savedEquipment
    }
  }

  private func delete() {
    if run({ try $0.deleteExercise(id: exercise.id) }) { onDeleted() }
  }

  @discardableResult
  private func run(_ change: (LocalDatabase) throws -> Void) -> Bool {
    do {
      try session.write(change)
      error = nil
      return true
    } catch {
      self.error = "\(error)"
      return false
    }
  }
}

/// "Muscles trained" over the exercise's muscles in grey ("Chest + ½
/// Triceps", "Quads, Glutes + ¾ Hamstrings"); the chevron opens the chip
/// groups (MusclePicker.swift). The exercise's page and a template's editor
/// share it.
struct MusclesRow: View {
  let value: ExerciseMuscles
  let onChange: (ExerciseMuscles) -> Void
  @State private var open = false

  var body: some View {
    Button {
      Motion.toggle($open)
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Muscles trained")
          Text(Muscles.text(value)).font(.sm).foregroundStyle(.secondary)
        }
        Spacer()
        Chevron(open: open)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    if open { MusclePicker(value: value, onChange: onChange) }
  }
}
