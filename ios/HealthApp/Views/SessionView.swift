// A workout (step 3): Done and
// the rest bar at the top, the recorded workout, one card per exercise with
// set rows (kg, reps, RIR, ✓ with grey numbers as placeholders), the
// rest time and note per exercise, changing, adding or removing exercises,
// and Reorder (2026-11-12: drag, then ask whether
// the template's order changes too). No Save button: each
// change is kept on the phone at once and sent 1.5 s after the last one, at
// once on Done or when leaving. Its sheets and the recorded card:
// SessionViewParts.swift; its saves and ways out: SessionViewSaving.swift.
import HealthCore
import HealthData
import SwiftUI

struct SessionView: View {
  let session: UserSession
  let sessionId: String
  /// Delete (or leaving it empty): the screen closes at once and its opener
  /// deletes it off the main thread, showing a failure (2026-11-26).
  let onDelete: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var screen: SessionScreen?
  @State private var gone = false
  /// Its readout stopped before the workout came (answer 10a).
  @State private var unreadable = false

  var body: some View {
    Group {
      if let screen {
        WorkoutEditor(session: session, screen: screen, close: { dismiss() }, onDelete: onDelete)
      } else if gone || unreadable {
        // As a deleted workout's: the line and ‹ Gym, so the screen can be left.
        NavigationStack {
          Text(gone ? "This workout was deleted." : ReadoutFailure.text)
            .foregroundStyle(.secondary)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("‹ Gym") { dismiss() } } }
        }
      } else {
        ProgressView()
      }
    }
    .task {
      let failed = await ReadoutFeed.run(session.readouts.session(sessionId), hadValue: screen != nil) { value in
        if let value { screen = value } else { gone = true }
      }
      if failed { unreadable = true }
    }
  }
}

struct WorkoutEditor: View {
  let session: UserSession
  /// Fresh from the database each time; the rows and list below are this
  /// screen's own from the first value on, so a save never resets them.
  let screen: SessionScreen
  let close: () -> Void
  let onDelete: (String) -> Void

  // Not private where the Watch part (SessionViewWatch.swift) uses them.
  @State var ids: [String]
  @State var rows: [String: [SetRow]]
  @State var created: [String: SessionExercise] = [:]
  @State private var picker: PickerMode?
  /// × on an exercise's only set: the exercise the question is about.
  @State private var removing: SessionExercise?
  @State private var rest: RestRun?
  // Not private where the saving part (SessionViewSaving.swift) uses them.
  @State var error: String?
  /// The last save's failure, until a save goes through: Done and ‹ Gym ask.
  @State var unsaved: String?
  @State var leaving: LeaveAsk?
  @State var finishing = false
  @State private var confirmDelete = false
  @State var askTemplate = false
  @State private var namingTemplate = false
  /// Reorder's list while its sheet is open; kept when the sheet closes.
  @State private var order: [String] = []
  @State private var reordering = false
  @State private var askTemplateOrder = false
  @State private var showHardSets = false
  /// Trained now, or an older workout edited (`SessionSets.isLive`),
  /// decided once when it opens.
  @State var live: Bool
  /// A Watch workout (step 2): every set id this screen has shown, so a
  /// save keeps the sets logged on the Watch meanwhile; the Watch change
  /// last taken in, and one waiting while a field is being typed in.
  @State var seen: Set<String>
  @State var takenAt: Double
  @State var takeInWaiting = false
  @Environment(\.scenePhase) private var scenePhase
  @FocusState var focused: Bool

  init(session: UserSession, screen: SessionScreen, close: @escaping () -> Void, onDelete: @escaping (String) -> Void) {
    self.session = session
    self.screen = screen
    self.close = close
    self.onDelete = onDelete
    let byId = Dictionary(screen.library.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    _live = State(initialValue: SessionSets.isLive(performedAt: screen.performedAt, now: Date()))
    _ids = State(initialValue: screen.exerciseIds)
    let rows = Dictionary(
      screen.exerciseIds.compactMap { id in byId[id].map { (id, Self.rows($0, screen.watch)) } }, uniquingKeysWith: { a, _ in a })
    _rows = State(initialValue: rows)
    // The rows shown as it opens too: an empty Watch row removed before the
    // first save must count as seen, or its removal isn't marked.
    _seen = State(initialValue: Set(screen.library.flatMap { $0.existingRows.map(\.id) } + rows.values.flatMap { $0.map(\.id) }))
    _takenAt = State(initialValue: screen.watch?.appliedAt ?? 0)
  }

  var byId: [String: SessionExercise] {
    var out = created
    for e in screen.library { out[e.id] = e }
    return out
  }

  var body: some View {
    let byId = byId
    let refused = SessionSets.refusals(ids, rows)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text("Workout").font(.xl3.weight(.bold)).padding(.horizontal, 4)
          if let r = screen.recorded { RecordedCard(recorded: r) }
          if let error { Text(error).font(.sm).foregroundStyle(.red).padding(.horizontal, 4) }
          ForEach(ids.compactMap { byId[$0] }) { vm in
            ExerciseCard(
              session: session, vm: vm, showRir: screen.showRir, live: live,
              rows: Binding(get: { rows[vm.id] ?? [] }, set: { update(vm.id, $0) }),
              refused: refused,
              focused: $focused,
              onSetDone: { seconds, last in setDone(vm, seconds: seconds, last: last) },
              onChangeExercise: { picker = .change(from: vm.exercise) },
              onRemoveExercise: {
                focused = false
                removing = vm
              })
          }
          Button("+ Add exercise") { picker = .add }
            .buttonStyle(.dashed)
          Button("Delete workout", role: .destructive) { confirmDelete = true }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
        .padding(16)
      }
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.background)
      .safeAreaInset(edge: .top, spacing: 0) {
        if rest != nil {
          RestBar(run: $rest).padding(.horizontal, 16).padding(.bottom, 8).background(.bar)
        }
      }
      // No date in the bar (2026-11-26, answer 2a): Recent sessions names the day.
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("‹ Gym") { leave() }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button { showHardSets = true } label: { Image(systemName: "chart.bar") }
            .accessibilityLabel("Hard sets per muscle")
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Reorder") {
            order = ids
            reordering = true
          }
          .disabled(ids.count < 2)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done", action: finish).fontWeight(.semibold).buttonStyle(.borderedProminent).disabled(finishing)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { focused = false }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
    }
    .confirmationDialog("Delete this workout?", isPresented: $confirmDelete, titleVisibility: .visible) {
      Button("Delete workout", role: .destructive) { delete() }
    } message: {
      Text("Its sets are deleted too.")
    }
    // An alert, not a confirmation dialog: iOS 26 draws the dialog as a
    // popover without Cancel, and answer 2a has Cancel.
    .alert(
      leaving?.question.title ?? "", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
      presenting: leaving
    ) { ask in
      Button("Leave without it", role: .destructive) { leaveWithout(ask) }
      Button("Cancel", role: .cancel) {}
    } message: { ask in
      Text(ask.question.reason)
    }
    .confirmationDialog("Save this workout as a template?", isPresented: $askTemplate, titleVisibility: .visible) {
      Button("Save as template") { namingTemplate = true }
      Button("Not now", role: .cancel) { close() }
    }
    .namePrompt("Template name", isPresented: $namingTemplate, button: "Save", onCancel: close, onSave: saveAsTemplate)
    .sheet(isPresented: $showHardSets) { HardSetsSheet(session: session) }
    .sheet(isPresented: $reordering, onDismiss: finishReorder) {
      ReorderSheet(names: byId.mapValues(\.exercise.name), order: $order)
    }
    .confirmationDialog(
      "Change the order of the template?", isPresented: $askTemplateOrder,
      titleVisibility: .visible
    ) {
      Button("Change template", action: changeTemplateOrder)
      Button("Only this workout", role: .cancel) {}
    }
    .sheet(item: $picker) { mode in
      ExercisePickerView(
        mode: mode,
        library: byId.values.filter { !ids.contains($0.id) }.map(\.exercise).sorted { $0.name.localizedCompare($1.name) == .orderedAscending },
        owned: byId.values.map(\.exercise.name),
        hasTemplate: screen.templateId != nil,
        loggedSets: { if case .change(let from) = mode { SessionSets.doneCount(rows[from.id]) } else { 0 } }(),
        onPick: { ex, also in if let vm = byId[ex.id] { pick(vm, mode: mode, alsoTemplate: also) } },
        onCreate: { e, also in create(e, mode: mode, alsoTemplate: also) },
        onRemove: { also in remove(mode: mode, alsoTemplate: also) })
    }
    .sheet(item: $removing) { vm in
      RemoveExerciseSheet(
        name: ExerciseCatalog.withoutBrackets(vm.exercise.name), loggedSets: SessionSets.doneCount(rows[vm.id]),
        onTemplate: screen.templateId != nil && screen.templateIds.contains(vm.id)
      ) { also in
        removing = nil
        removeExercise(vm.id, alsoTemplate: also)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      // Leaving the app: what follows a save runs at once.
      if phase != .active { Task { await session.afterSave() } }
    }
    .onChange(of: screen.watch?.appliedAt) { takeInFromWatch() }
    .onChange(of: focused) { if !focused && takeInWaiting { takeInFromWatch() } }
  }

  // MARK: - Saving: SessionViewSaving.swift (the Watch part: SessionViewWatch.swift)

  /// A set was logged: rest, except after an exercise's last set (unless Settings asks for it).
  private func setDone(_ vm: SessionExercise, seconds: Int, last: Bool) {
    if !live || (last && !screen.restAfterLastSet) {
      rest = nil
    } else {
      let t = epochMs(Date())
      rest = RestRun(endAt: t + Double(seconds) * 1000, total: seconds, label: vm.exercise.name)
    }
  }

  // MARK: - The workout's exercises (`apply`: SessionViewSaving.swift)

  /// Reorder closed (Done or a swipe down): the workout keeps the new order
  /// (its list and its sets' positions); then, when it follows a template
  /// whose order would change, ask whether the template changes too.
  private func finishReorder() {
    guard order != ids, Set(order) == Set(ids) else { return }
    apply((ids: order, rowsByEx: rows))
    if screen.templateId != nil, SessionSets.templateOrder(workout: order, template: screen.templateIds) != screen.templateIds {
      askTemplateOrder = true
    }
  }

  private func changeTemplateOrder() {
    guard let templateId = screen.templateId else { return }
    let next = SessionSets.templateOrder(workout: ids, template: screen.templateIds)
    do {
      try session.write { try $0.setTemplateOrder(templateId: templateId, exerciseIds: next) }
    } catch {
      self.error = "Couldn't change the template's order: \(error)"
    }
  }

  /// "… and update template", saved with the workout's change.
  private func templateChange(_ also: Bool, from: String?, to: String?) -> TemplateChange? {
    guard also, let templateId = screen.templateId else { return nil }
    return TemplateChange(templateId: templateId, from: from, to: to)
  }

  /// `made`: an exercise made in the picker, saved with the change.
  private func pick(_ vm: SessionExercise, mode: PickerMode, alsoTemplate: Bool, made: NewExercise? = nil) {
    switch mode {
    case .change(let from):
      apply(
        SessionSets.swapExercise(ids, rows, from: from.id, to: vm.id, rows: vm.initialRows()), made: made,
        template: templateChange(alsoTemplate, from: from.id, to: vm.id))
    case .add:
      apply(
        SessionSets.addExercise(ids, rows, id: vm.id, rows: vm.initialRows()), made: made,
        template: templateChange(alsoTemplate, from: nil, to: vm.id))
    case .addToTemplate: break
    }
    picker = nil
  }

  private func create(_ e: NewExercise, mode: PickerMode, alsoTemplate: Bool) {
    let vm = SessionExercise.made(e)
    created[vm.id] = vm
    pick(vm, mode: mode, alsoTemplate: alsoTemplate, made: e)
  }

  private func remove(mode: PickerMode, alsoTemplate: Bool) {
    guard case .change(let from) = mode else { return }
    removeExercise(from.id, alsoTemplate: alsoTemplate)
    picker = nil
  }

  /// The exercise out of this workout with its sets (and off its template
  /// with `alsoTemplate`): the picker's Delete buttons and × on its only
  /// set. A failure shows the screen's red line.
  private func removeExercise(_ id: String, alsoTemplate: Bool) {
    withAnimation(Motion.change) {
      apply(SessionSets.removeExercise(ids, rows, id: id), template: templateChange(alsoTemplate, from: id, to: nil))
    }
  }
}
