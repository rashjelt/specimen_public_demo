// Train's templates (2026-11-12, several templates; the name pills are in
// TemplatePills.swift): the chosen template's card, Start workout and
// Start empty workout under it, the archived templates, the name prompt (+ New,
// Duplicate, Save as template), Your exercises' screen and Recent
// sessions' screen (own screens step 5). Moved out of TrainView.swift.
import HealthCore
import HealthData
import SwiftUI

/// The template's card (2026-11-13, one card): the name and Edit; a grey
/// line naming the exercises that opens to the full list (each with its
/// sets, to its history), reading "<n> exercises" while open so nothing
/// shows twice. Start workout sits under the card (`StartButtons`).
struct TemplateSection: View {
  let session: UserSession
  let template: TrainTemplate
  /// The exercise list, closed each time Train opens.
  @Binding var open: Bool
  let edit: () -> Void

  var body: some View {
    // The name and Edit inside the card: a button, since a
    // NavigationLink in a row adds the row's chevron after Edit.
    Section {
      HStack {
        // The words crossfade as the card resizes, so the old text isn't
        // stretched across the new height. Not `Motion.textSwap`: its
        // fade-out-then-in left the card blank for half the move.
        Text(template.name).font(.lg.weight(.semibold))
          .id(template.id).transition(.opacity)
        Spacer()
        Button("Edit", action: edit)
          .font(.sm.weight(.medium))
          .foregroundStyle(.tint)
          .buttonStyle(.borderless)
      }
      .rowPadding(top: 16, bottom: template.items.isEmpty ? 16 : 6)
      .listRowSeparator(.hidden, edges: .bottom)
      if !template.items.isEmpty {
        Button {
          Motion.toggle($open)
        } label: {
          HStack {
            Text(open ? count : template.items.map(\.exercise.name).joined(separator: ", "))
              .font(.sm)
              .foregroundStyle(.secondary)
              .lineLimit(2)
              .multilineTextAlignment(.leading)
              .id(template.id).transition(.opacity)
            Spacer()
            Chevron(open: open)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowPadding(10)
        .listRowSeparator(.hidden, edges: open ? [] : .bottom)
        if open {
          ForEach(template.items) { it in
            NavigationLink {
              ExerciseHistoryView(session: session, exerciseId: it.exercise.id)
            } label: {
              LabeledContent(it.exercise.name) { Text("\(it.targetSets) sets").font(.sm).monospacedDigit() }
            }
            .rowPadding(10)
          }
        }
      }
    }
    // Start workout and Start empty workout belong to this card: 8 pt under
    // it, as between the two buttons (user's call, 2026-11-25).
    .listSectionSpacing(.custom(startGap))
  }

  private var count: String {
    template.items.count == 1 ? "1 exercise" : "\(template.items.count) exercises"
  }
}

/// Before any template: the line in a card (+ New is in the chips above).
struct NoTemplateSection: View {
  var body: some View {
    Section {
      Text("No template yet").fontWeight(.medium)
        .frame(maxWidth: .infinity)
        .rowPadding(24)
    }
    .listSectionSpacing(.custom(startGap))
  }
}

/// The gap between the template's card and its Start buttons, the same as
/// between the two buttons (`StartButtons`' spacing).
let startGap: CGFloat = 8

/// Train → Archived: the archived templates, each with Restore, which puts
/// it back in the chips. Back to Train once none is left.
struct ArchivedTemplatesView: View {
  let session: UserSession
  @State private var templates: [TrainTemplate]
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  /// `first`: Train's copy, drawn as the screen slides in.
  init(session: UserSession, first: [TrainTemplate]) {
    self.session = session
    _templates = State(initialValue: first)
  }

  var body: some View {
    CardList {
      Section {
        ForEach(templates) { t in
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(t.name).fontWeight(.medium)
              Text(t.items.count == 1 ? "1 exercise" : "\(t.items.count) exercises")
                .font(.sm)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Restore") { restore(t.id) }.buttonStyle(.chip)
          }
          .rowPadding(14)
        }
      }
      if let error { Section { Text(error).font(.sm).foregroundStyle(.red) } }
    }
    .navigationTitle("Archived templates")
    .navigationBarTitleDisplayMode(.inline)
    .task {
      // A stop keeps Gym's copy on screen and only logs (answer 1a).
      _ = await ReadoutFeed.run(session.readouts.train(), name: "archivedTemplates", hadValue: true) { value in
        templates = value.archived
        if templates.isEmpty { dismiss() }
      }
    }
  }

  private func restore(_ id: String) {
    do {
      try session.write { try $0.setTemplateArchived(id: id, archived: false) }
      error = nil
    } catch {
      self.error = "Couldn't restore the template on this phone: \(error)"
    }
  }
}

/// Under the template's card, as Food's + Add food and Suggest a meal:
/// Start workout in the accent fill, Start empty workout a `.card` 8 pt
/// under it; with no template, Start empty workout takes the fill (as on
/// the Watch), so the screen keeps one main button.
struct StartButtons: View {
  let startTemplate: (() -> Void)?
  let startEmpty: () -> Void

  var body: some View {
    Section {
      VStack(spacing: startGap) {
        // The pills' tick on both (2026-11-25): starting a workout is felt.
        if let startTemplate {
          Button("Start workout") { Haptic.tap(); startTemplate() }.buttonStyle(.accentFill)
          Button("Start empty workout") { Haptic.tap(); startEmpty() }.buttonStyle(.card)
        } else {
          Button("Start empty workout") { Haptic.tap(); startEmpty() }.buttonStyle(.accentFill)
        }
      }
    }
    .bareRow()
  }
}

extension View {
  /// Asks for a name in an alert (+ New, Duplicate, Save as template);
  /// the button stays off while the name is blank.
  func namePrompt(
    _ title: String, isPresented: Binding<Bool>, initial: String = "", button: String,
    onCancel: @escaping () -> Void = {}, onSave: @escaping (String) -> Void
  ) -> some View {
    modifier(NamePrompt(title: title, isPresented: isPresented, initial: initial, button: button, onCancel: onCancel, onSave: onSave))
  }
}

private struct NamePrompt: ViewModifier {
  let title: String
  @Binding var isPresented: Bool
  let initial: String
  let button: String
  let onCancel: () -> Void
  let onSave: (String) -> Void
  @State private var name = ""

  func body(content: Content) -> some View {
    content
      .alert(title, isPresented: $isPresented) {
        TextField("Name", text: $name)
        Button("Cancel", role: .cancel, action: onCancel)
        Button(button) { onSave(name) }
          .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      .onChange(of: isPresented) { _, on in if on { name = initial } }
  }
}

/// Train → Your exercises (2026-11-18), a screen of its own: under grey
/// headings, the exercises on a template (archived ones too, with 0 sets
/// for one not done yet), then the others with history. Each opens its
/// history.
struct YourExercisesView: View {
  let session: UserSession
  @State private var lists: (onTemplate: [ExerciseWithSets], others: [ExerciseWithSets])

  /// `first`: Train's copy, drawn as the screen slides in.
  init(session: UserSession, first: TrainHome) {
    self.session = session
    _lists = State(initialValue: (first.onTemplate, first.others))
  }

  var body: some View {
    CardList {
      if !lists.onTemplate.isEmpty {
        Section(heading: "Exercises on a template") { rows(lists.onTemplate) }
      }
      if !lists.others.isEmpty {
        Section(heading: "Exercises not on a template") { rows(lists.others) }
      }
    }
    .inlineTitle("Your exercises")
    .task {
      _ = await ReadoutFeed.run(session.readouts.train(), name: "yourExercises", hadValue: true) { value in
        lists = (value.onTemplate, value.others)
      }
    }
  }

  private func rows(_ exercises: [ExerciseWithSets]) -> some View {
    ForEach(exercises) { e in
      NavigationLink {
        ExerciseHistoryView(session: session, exerciseId: e.id)
      } label: {
        LabeledContent(e.exercise.name) {
          Text(e.setCount == 1 ? "1 set" : "\(e.setCount) sets").font(.sm).monospacedDigit()
        }
      }
      .rowPadding(10)
    }
  }
}

/// Gym → Recent sessions (own screens step 5, 2026-11-26), a screen of its
/// own: opened in place on Gym it was 1 125 pt against a 742 pt page, and a
/// List runs an opening that tall too fast (docs/own-screens-plan.md). The
/// last 12 workouts: "12 Nov, Full Body A" (the date alone without a
/// template), working sets and volume, minutes and kcal. Tap to open the
/// workout, swipe left to delete.
struct RecentSessionsView: View {
  let session: UserSession
  /// A workout closed here: Gym reads again too (its `closedWorkouts`).
  let closed: () -> Void
  @State private var rows: [SessionSummaryRow]
  /// Deleted here and not yet gone from the readout: hidden at once
  /// (2026-11-26), back if the delete fails.
  @State private var hidden: Set<String> = []
  @State private var open: OpenWorkout?
  @State private var error: String?
  /// Each session's minutes and counted kcal (2026-11-21), in a task of its
  /// own: it reads months of activity, apart from the rows.
  @State private var energy: [String: SessionEnergy] = [:]
  /// Workouts closed here: each restarts the screen's readouts, which
  /// stopped under the full screen.
  @State private var closedWorkouts = 0

  /// `first`: Gym's copy, drawn as the screen slides in.
  init(session: UserSession, first: TrainHome, closed: @escaping () -> Void) {
    self.session = session
    self.closed = closed
    _rows = State(initialValue: first.recent)
  }

  var body: some View {
    CardList {
      Section {
        let shown = rows.filter { !hidden.contains($0.id) }
        if shown.isEmpty {
          Text("No sessions logged yet.").foregroundStyle(.secondary)
        }
        ForEach(shown) { row($0) }
        if let error { Text(error).foregroundStyle(.red) }
      }
    }
    .inlineTitle("Recent sessions")
    .task(id: closedWorkouts) {
      _ = await ReadoutFeed.run(session.readouts.train(), name: "recentSessions", hadValue: true) { value in
        // The 13th slides in under the others as a deleted one goes.
        withAnimation(Motion.change) {
          rows = value.recent
          hidden.formIntersection(value.recent.map(\.id))
        }
      }
    }
    // Minutes and kcal: a stop leaves the rows without them and only logs (answer 2a).
    .task(id: closedWorkouts) {
      _ = await ReadoutFeed.run(session.readouts.sessionEnergy(), name: "sessionEnergy", hadValue: false) { energy = $0 }
    }
    .fullScreenCover(
      item: $open,
      onDismiss: {
        closedWorkouts += 1
        closed()
      }
    ) { w in SessionView(session: session, sessionId: w.id, onDelete: delete) }
  }

  /// A swipe's Delete, or the workout's own (its screen closed already):
  /// the row goes at once and the write runs off the main thread, where it
  /// waited behind a sync's (2026-11-26). A failure brings the row back
  /// with the red line.
  private func delete(_ id: String) {
    withAnimation(Motion.change) { _ = hidden.insert(id) }
    Task {
      do {
        try await session.writeOffMain { try $0.deleteSession(id: id) }
        error = nil
      } catch {
        withAnimation(Motion.change) {
          _ = hidden.remove(id)
          self.error = "Couldn't delete on this phone: \(error)"
        }
      }
    }
  }

  /// "31 min, 165 kcal"; minutes alone when the goal counted none.
  private func energyLine(_ id: String) -> String? {
    guard let e = energy[id] else { return nil }
    let minutes = "\(Format.metric(jsRound(e.minutes))) min"
    return e.kcal.map { "\(minutes), \(Format.metric($0)) kcal" } ?? minutes
  }

  private func row(_ s: SessionSummaryRow) -> some View {
    Button {
      open = OpenWorkout(id: s.id)
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text([s.performedAt.map { Format.shortDate($0) } ?? "—", s.templateName].compactMap { $0 }.joined(separator: ", "))
            .fontWeight(.medium)
          Text("\(s.workingSets) working sets, \(Format.metric(s.volumeLoad)) kg volume")
            .font(.sm)
            .foregroundStyle(.secondary)
            .monospacedDigit()
          if let line = energyLine(s.id) {
            Text(line).font(.sm).foregroundStyle(.secondary).monospacedDigit()
          }
        }
        Spacer()
        ScreenChevron()
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    // No destructive role (`swipeButtons`): with it iOS removed the row
    // itself and expected one fewer, but the list keeping the newest 12
    // slid the 13th in, and it crashed (2026-11-11). The row is hidden in
    // our own state instead (`delete`), the 13th added when the readout
    // drops the deleted one (checked on the Simulator, 2026-11-26).
    .swipeButtons([SwipeButton("Delete", tint: .red) { delete(s.id) }], py: 16)
  }
}
