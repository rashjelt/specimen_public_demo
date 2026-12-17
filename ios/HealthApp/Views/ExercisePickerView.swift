// The exercise picker, moved out of SessionView.swift
// on 2026-11-12 so the template editor uses it too: search, + New exercise,
// your exercises, then the built-in list (All exercises, step 2 of
// docs/train-templates-plan.md); tap one, then the action. During a workout: change one
// exercise (or remove it) or add one, each also on the template when the
// workout has one. In the template editor: one button, Add to template.
import HealthCore
import HealthData
import SwiftUI

/// What the picker sheet is for.
enum PickerMode: Identifiable {
  /// A workout: change this exercise (or remove it).
  case change(from: TrainExercise)
  /// A workout: add one.
  case add
  /// The template editor: add one to the template.
  case addToTemplate

  var id: String {
    switch self {
    case .change(let from): "change:\(from.id)"
    case .add: "add"
    case .addToTemplate: "template"
    }
  }
}

/// What is chosen: one of the user's exercises, or a list entry's variant.
private enum PickerChoice: Equatable {
  case own(String)
  case entry(movement: String, equipment: String)
}

/// A red line says when logged sets would go. Below the user's own
/// exercises, the built-in list (HealthCore `ExerciseCatalog`): a movement
/// opens its equipment chips, and a chip is a new exercise of the user's.
struct ExercisePickerView: View {
  let mode: PickerMode
  /// The exercises that can be picked (not already in the workout or on the template).
  let library: [TrainExercise]
  /// Every exercise name the user has: the list leaves those variants out.
  let owned: [String]
  /// The workout has a template: "… and update template" too.
  var hasTemplate = false
  var loggedSets = 0
  let onPick: (TrainExercise, Bool) -> Void
  let onCreate: (NewExercise, Bool) -> Void
  var onRemove: (Bool) -> Void = { _ in }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accent) private var accent
  @State private var query = ""
  @State private var chosen: PickerChoice?
  @State private var open: String?
  @State private var creating = false

  private var change: Bool { if case .change = mode { true } else { false } }
  private var toTemplate: Bool { if case .addToTemplate = mode { true } else { false } }
  private var fromName: String { if case .change(let from) = mode { from.name } else { "" } }
  private var action: String { change ? "Change exercise" : toTemplate ? "Add to template" : "Add exercise" }

  private var shown: [TrainExercise] {
    library.filter { ExerciseCatalog.matches(name: $0.name, primary: $0.muscles.primary, query: query) }
  }

  var body: some View {
    NavigationStack {
      Group {
        if creating {
          NewExerciseForm(action: action, hasTemplate: hasTemplate, setsLine: setsLine, onBack: { withAnimation(Motion.change) { creating = false } }) { e, also in
            onCreate(e, also)
          }
        } else {
          let entries = ExerciseCatalog.missing(owned: owned, query: query)
          CardList {
            Section {
              Button("+ New exercise") { withAnimation(Motion.change) { creating = true } }.fontWeight(.semibold)
            }
            if !shown.isEmpty || query.isEmpty {
              Section("Your exercises") {
                if shown.isEmpty {
                  Text(toTemplate ? "Every exercise is on this template." : "Every exercise is in this workout.").foregroundStyle(.secondary)
                }
                ForEach(shown) { ownRow($0) }
              }
            }
            if !entries.isEmpty {
              Section("All exercises") {
                ForEach(entries, id: \.movement.id) { entryRow($0.movement, $0.equipment) }
              }
            } else if shown.isEmpty && !query.isEmpty {
              Text("Nothing found.").foregroundStyle(.secondary)
            }
          }
          .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
          .safeAreaInset(edge: .bottom) { footer }
        }
      }
      .inlineTitle(change ? "Change \(fromName)" : "Add exercise")
      .sheetButtons(cancel: SheetButton("Cancel") { dismiss() })
    }
  }

  @ViewBuilder private var setsLine: some View {
    if change && loggedSets > 0 {
      Text("\(loggedSets == 1 ? "1 set" : "\(loggedSets) sets") of \(fromName) logged in this workout will be removed. Earlier workouts keep theirs.")
        .font(.sm)
        .foregroundStyle(.red)
        .multilineTextAlignment(.center)
    }
  }

  private func ownRow(_ ex: TrainExercise) -> some View {
    let on = chosen == .own(ex.id)
    return Button {
      chosen = on ? nil : .own(ex.id)
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(ex.name).fontWeight(.medium)
          Text(ex.musclesText).font(.sm).foregroundStyle(.secondary)
        }
        Spacer()
        if on { Image(systemName: "checkmark").foregroundStyle(.tint) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .listRowBackground(on ? accent.opacity(0.1) : nil)
  }

  /// A movement; open, its equipment chips (only the variants the user
  /// doesn't have). One variant left: the row is that exercise, picked
  /// with one tap like the user's own (2026-11-24).
  @ViewBuilder private func entryRow(_ m: CatalogMovement, _ equipment: [String]) -> some View {
    if equipment.count == 1 { singleEntryRow(m, equipment[0]) } else { chipsEntryRow(m, equipment) }
  }

  private func singleEntryRow(_ m: CatalogMovement, _ equipment: String) -> some View {
    let on = chosen == .entry(movement: m.name, equipment: equipment)
    return Button {
      chosen = on ? nil : .entry(movement: m.name, equipment: equipment)
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(m.name(with: equipment)).fontWeight(.medium)
          Text(Muscles.text(m.muscles)).font(.sm).foregroundStyle(.secondary)
        }
        Spacer()
        if on { Image(systemName: "checkmark").foregroundStyle(.tint) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .listRowBackground(on ? accent.opacity(0.1) : nil)
  }

  private func chipsEntryRow(_ m: CatalogMovement, _ equipment: [String]) -> some View {
    let isOpen = open == m.name
    let picked: String? = if case .entry(m.name, let e) = chosen { e } else { nil }
    return VStack(alignment: .leading, spacing: 8) {
      Button {
        // No animation: the chips open inside this row (Motion.appear).
        open = isOpen ? nil : m.name
        if isOpen, picked != nil { chosen = nil }
      } label: {
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(m.name).fontWeight(.medium)
            Text(Muscles.text(m.muscles)).font(.sm).foregroundStyle(.secondary)
          }
          Spacer()
          Chevron(open: isOpen)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if isOpen {
        FlowChips(items: equipment, on: picked.map { [$0] } ?? []) { e in
          chosen = picked == e ? nil : .entry(movement: m.name, equipment: e)
        }
        .transition(Motion.appear)
      }
    }
    .listRowBackground(picked != nil ? accent.opacity(0.1) : nil)
  }

  /// The chosen list entry as a new exercise: its name, muscles and equipment
/// (and, unseen, the equipment's weight step).
  private func newExercise(_ movement: String, _ equipment: String) -> NewExercise? {
    guard let m = ExerciseCatalog.movements.first(where: { $0.name == movement }) else { return nil }
    return NewExercise(
      name: m.name(with: equipment), muscleGroup: m.primary, secondaryMuscles: m.secondary, equipment: equipment,
      incrementKg: Equipment.step(equipment))
  }

  /// Only what can be done now: the buttons once an exercise is chosen, removing before that.
  private var footer: some View {
    VStack(spacing: 8) {
      setsLine
      if case .own(let id) = chosen, let ex = shown.first(where: { $0.id == id }) {
        ActionButtons(action: action, hasTemplate: hasTemplate, disabled: false) { onPick(ex, $0) }
      } else if case .entry(let movement, let equipment) = chosen, let e = newExercise(movement, equipment) {
        ActionButtons(action: action, hasTemplate: hasTemplate, disabled: false) { onCreate(e, $0) }
      } else {
        Text(change ? "Tap an exercise above to change to it." : "Tap an exercise above to add it.")
          .font(.sm).foregroundStyle(.secondary)
        if change {
          Button("Delete from workout", role: .destructive) { onRemove(false) }.fontWeight(.semibold)
          if hasTemplate {
            Button("Delete from template too", role: .destructive) { onRemove(true) }.font(.sm)
          }
        }
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity)
    .background(.bar)
  }
}

/// Change (or Add) exercise, and the same with the template too: the choice is the button.
struct ActionButtons: View {
  let action: String
  let hasTemplate: Bool
  let disabled: Bool
  let run: (Bool) -> Void

  var body: some View {
    VStack(spacing: 8) {
      Button(action) { run(false) }.buttonStyle(.accentFill)
      if hasTemplate {
        Button("\(action) and update template") { run(true) }.buttonStyle(.card)
      }
    }
    .disabled(disabled)
  }
}

/// A new exercise: name, muscles (guessed from the name until picked) and
/// equipment.
struct NewExerciseForm<Line: View>: View {
  let action: String
  let hasTemplate: Bool
  let setsLine: Line
  let onBack: () -> Void
  let onDone: (NewExercise, Bool) -> Void

  @State private var name = ""
  @State private var picked: ExerciseMuscles?
  @State private var equipment = "Machine"

  var body: some View {
    let muscles = picked ?? Muscles.guess(name)
    CardList {
      Section {
        TextField("Exercise name", text: $name)
        MusclePicker(value: muscles) { picked = $0 }
        Picker("Equipment", selection: $equipment) {
          ForEach(Equipment.all, id: \.self) { Text($0) }
        }
      }
      Section { setsLine }
      // Its own rows, so a card above keeps its rounded corners.
      Section {
        ActionButtons(action: action, hasTemplate: hasTemplate, disabled: name.trimmingCharacters(in: .whitespaces).isEmpty) { also in
          onDone(
            NewExercise(
              name: name.trimmingCharacters(in: .whitespacesAndNewlines), muscleGroup: muscles.primary,
              secondaryMuscles: picked?.secondary, secondaryShares: picked?.shares, equipment: equipment,
              // No step field (2026-11-12): the column still gets the equipment's step.
              incrementKg: Equipment.step(equipment)),
            also)
        }
        .bareRow()
        Button("Back to your exercises", action: onBack).frame(maxWidth: .infinity).foregroundStyle(.secondary)
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      }
    }
  }
}
