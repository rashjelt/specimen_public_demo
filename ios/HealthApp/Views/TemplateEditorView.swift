// The template editor (step 3, several templates 2026-11-12): the
// name at the top; per exercise its sets and muscles, Remove, each saved
// at once (TemplateRowEditor); + Add exercise (the picker, 3 sets of
// 8–12); Duplicate, Archive template and Delete template. Reorder at the
// top (2026-11-24, for the ↑ ↓): only the exercises, held and dragged.
import HealthCore
import HealthData
import SwiftUI

struct TemplateEditorView: View {
  let session: UserSession
  /// Duplicate switches to the copy: Train chooses it too.
  let opened: (String) -> Void
  @State private var id: String
  @State private var template: TrainTemplate?
  @State private var library: [TrainExercise] = []
  @State private var name: String
  @State private var savedName: String
  @State private var adding = false
  @State private var duplicating = false
  @State private var confirmDelete = false
  @State private var reordering = false
  /// The rows' ids as dragged, ahead of the readout.
  @State private var order: [String] = []
  @State private var error: String?
  /// The readout stopped before this template was read (answer 10a).
  @State private var unreadable = false
  @Environment(\.dismiss) private var dismiss

  /// `first`: Train's copy, drawn as the screen slides in.
  init(session: UserSession, templateId: String, first: TrainTemplate? = nil, opened: @escaping (String) -> Void = { _ in }) {
    self.session = session
    self.opened = opened
    _id = State(initialValue: templateId)
    _template = State(initialValue: first)
    _name = State(initialValue: first?.name ?? "")
    _savedName = State(initialValue: first?.name ?? "")
  }

  var body: some View {
    CardList {
      if reordering, let t = template {
        if let error { Section { Text(error).font(.sm).foregroundStyle(.red) } }
        OrderCard(shown: rows(t), title: "Reorder exercises", hint: "Hold an exercise and drag it to move it.") { from, to in
          move(t, from: from, to: to)
        }
      } else if template == nil && unreadable {
        // The line alone (answer 4a): a name typed here couldn't be saved.
        Section { UnreadableLine() }
      } else {
        Section {
          TextField("Template name", text: $name)
            .font(.lg.weight(.semibold))
            .submitLabel(.done)
            .onSubmit(rename)
        }
        if let error { Section { Text(error).font(.sm).foregroundStyle(.red) } }
      }
      if !reordering, let t = template {
        ForEach(t.items) { it in
          TemplateRowEditor(session: session, item: it).id(it.id)
        }
        Section {
          Button("+ Add exercise") { adding = true }.fontWeight(.medium)
        }
        Section {
          Button("Duplicate") { duplicating = true }
          Button("Archive template", action: archive)
          Button("Delete template", role: .destructive) { confirmDelete = true }
        }
      }
    }
    .navigationTitle(template?.name ?? "Template")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button(reordering ? "Done" : "Reorder") {
          rename()
          order = template?.items.map(\.id) ?? []
          withAnimation(Motion.change) { reordering.toggle() }
        }
        .disabled(!reordering && (template?.items.count ?? 0) < 2)
      }
    }
    .onChange(of: template?.items.map(\.id)) { _, ids in order = ids ?? [] }
    .scrollDismissesKeyboard(.interactively)
    .onDisappear(perform: rename)
    .confirmationDialog("Delete \(template?.name ?? "")?", isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Delete template", role: .destructive, action: delete)
    } message: {
      Text("The workouts done from this template keep their data.")
    }
    .namePrompt("Duplicate", isPresented: $duplicating, initial: "\(template?.name ?? "") (copy)", button: "Duplicate", onSave: duplicate)
    .sheet(isPresented: $adding) {
      let on = Set(template?.items.map(\.exercise.id) ?? [])
      ExercisePickerView(
        mode: .addToTemplate, library: library.filter { !on.contains($0.id) }, owned: library.map(\.name),
        onPick: { ex, _ in add { try $0.addToTemplate(id, exerciseId: ex.id) } },
        onCreate: { e, _ in add { try $0.addExerciseToTemplate(templateId: id, exercise: e, numbers: .standard) } })
    }
    .task(id: id) {
      let failed = await ReadoutFeed.run(session.readouts.train(), name: "templateEditor", hadValue: template != nil) { value in
        guard let t = value.templates.first(where: { $0.id == id }) else {
          // Deleted (here or on another device): back to Train.
          if template != nil {
            template = nil
            dismiss()
          }
          return
        }
        if template == nil { (name, savedName) = (t.name, t.name) }
        template = t
        library = value.library
      }
      if failed { unreadable = true }
    }
  }

  private func rename() {
    let next = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard next != savedName, template != nil else { return }
    do {
      try session.write { try $0.renameTemplate(id: id, name: next) }
      savedName = next
      error = nil
    } catch {
      self.error = "\(error)"
    }
  }

  /// The rows in the dragged order; a row the readout no longer has drops out.
  private func rows(_ t: TrainTemplate) -> [(key: String, name: String)] {
    let names = Dictionary(t.items.map { ($0.id, $0.exercise.name) }, uniquingKeysWith: { a, _ in a })
    return order.compactMap { id in names[id].map { (id, $0) } }
  }

  /// Saved at each drop. Failed: back to the stored order.
  private func move(_ t: TrainTemplate, from: IndexSet, to: Int) {
    order = SessionSets.moved(order, from: from, to: to)
    let exercises = Dictionary(t.items.map { ($0.id, $0.exercise.id) }, uniquingKeysWith: { a, _ in a })
    do {
      try session.write { try $0.setTemplateOrder(templateId: id, exerciseIds: order.compactMap { exercises[$0] }) }
      error = nil
    } catch {
      self.error = "Couldn't save the order on this phone: \(error)"
      order = t.items.map(\.id)
    }
  }

  private func add(_ change: (LocalDatabase) throws -> Void) {
    do {
      try session.write(change)
      error = nil
    } catch {
      self.error = "\(error)"
    }
    adding = false
  }

  /// The copy opens here in place of the original.
  private func duplicate(_ copyName: String) {
    rename()
    do {
      let copy = try session.write { try $0.duplicateTemplate(id: id, name: copyName) }
      error = nil
      template = nil
      id = copy
      opened(copy)
    } catch {
      self.error = "\(error)"
    }
  }

  /// Off Train's chips (Train → Archived restores it); back to Train.
  private func archive() {
    rename()
    do {
      try session.write { try $0.setTemplateArchived(id: id, archived: true) }
      error = nil
      dismiss()
    } catch {
      self.error = "Couldn't archive the template on this phone: \(error)"
    }
  }

  private func delete() {
    do {
      try session.write { try $0.deleteTemplate(id: id) }
      // nil first, so leaving doesn't rename what's gone.
      template = nil
      dismiss()
    } catch {
      self.error = "Couldn't delete the template on this phone: \(error)"
    }
  }
}

/// One exercise in the editor: its name, sets as a stepper, its muscles
/// (MusclesRow, as on the exercise's page) and Remove. Every change saves
/// at once (2026-11-12, no Save button). The rep range and weight step are
/// no longer shown here; their stored values stay as they are.
struct TemplateRowEditor: View {
  let session: UserSession
  let item: TemplateRow

  @State private var sets: Int
  @State private var muscles: ExerciseMuscles
  @State private var confirmRemove = false
  @State private var error: String?

  init(session: UserSession, item: TemplateRow) {
    self.session = session
    self.item = item
    _sets = State(initialValue: item.targetSets)
    _muscles = State(initialValue: item.exercise.muscles)
  }

  var body: some View {
    Section {
      Text(item.exercise.name).fontWeight(.medium)
      Stepper(value: $sets, in: TemplateRowEditor.setRange) {
        Text(sets == 1 ? "1 set" : "\(sets) sets").monospacedDigit()
      }
      .onChange(of: sets) { _, n in saveSets(n) }
      MusclesRow(value: muscles) { next in
        let before = muscles
        muscles = next
        saveMuscles(next)
        // Not saved: the row shows what is stored, with the error.
        if error != nil { muscles = before }
      }
      if let error { Text(error).font(.sm).foregroundStyle(.red) }
      Button("Remove", role: .destructive) { confirmRemove = true }.buttonStyle(.borderless)
    }
    .confirmationDialog("Remove \(item.exercise.name) from the template?", isPresented: $confirmRemove, titleVisibility: .visible) {
      Button("Remove", role: .destructive) { remove() }
    }
  }

  /// What TrainChecks.template allows.
  static let setRange = 1...20

  /// The sets only; the stored rep range goes back as it is.
  private func saveSets(_ n: Int) {
    let numbers = TemplateNumbers(targetSets: n, repLow: item.repLow, repHigh: item.repHigh)
    run { try $0.updateTemplateExercise(id: item.id, numbers: numbers) }
  }

  private func saveMuscles(_ m: ExerciseMuscles) {
    run {
      try $0.updateExerciseMuscles(exerciseId: item.exercise.id, primary: m.primary, secondary: m.secondary, shares: m.shares)
    }
  }

  private func remove() {
    run { try $0.removeTemplateExercise(id: item.id) }
  }

  private func run(_ change: (LocalDatabase) throws -> Void) {
    do {
      try session.write(change)
      error = nil
    } catch {
      self.error = "\(error)"
    }
  }
}
