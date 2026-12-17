// The workout screen's sheets and its recorded card, moved out of
// SessionView.swift (2026-11-26, workout polish step C) to keep that file
// short: Reorder, the chart button's Hard sets, the recorded workout, and
// the question × on an exercise's only set asks.
import HealthCore
import HealthData
import SwiftUI

/// Reorder: the workout's exercises with drag handles; Done keeps the order.
struct ReorderSheet: View {
  let names: [String: String]
  @Binding var order: [String]
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      CardList {
        ForEach(order, id: \.self) { Text(names[$0] ?? "") }
          .onMove { order = SessionSets.moved(order, from: $0, to: $1) }
      }
      .environment(\.editMode, .constant(.active))
      .inlineTitle("Reorder")
      .sheetButtons(confirm: SheetButton("Done") { dismiss() })
    }
  }
}

/// The workout's chart button (2026-11-24): Gym's Hard sets per muscle
/// card, this workout's saved sets included.
struct HardSetsSheet: View {
  let session: UserSession
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      CardList {
        Observed(values: session.readouts.hardSets) {
          MuscleLoadSection(hardSets: Muscles.shown($0, off: session.hardSetsOff))
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .sheetButtons(confirm: SheetButton("Done") { dismiss() })
    }
  }
}

/// The Watch's (or Oura's) workout recorded around the session.
struct RecordedCard: View {
  let recorded: RecordedWorkout

  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Text("Recorded workout").fontWeight(.medium)
        Spacer()
        Text(recorded.source == "apple_health" ? "Apple Watch" : "Oura").font(.xs).foregroundStyle(.secondary)
      }
      HStack {
        cell(Format.hoursMinutes(Double(recorded.durationS) / 60), "time")
        cell(recorded.avgHr.map(String.init) ?? "—", "avg HR")
        cell(recorded.maxHr.map(String.init) ?? "—", "max HR")
        if recorded.showsKcal { cell(recorded.activeKcal.map(String.init) ?? "—", "kcal") }
      }
    }
    .font(.sm)
    .monospacedDigit()
    .padding(16)
    .cardBackground()
  }

  private func cell(_ value: String, _ label: String) -> some View {
    VStack(spacing: 2) {
      Text(value).fontWeight(.semibold)
      Text(label).font(.xs).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
  }
}

/// × on an exercise's only set (2026-11-26, answer 1): a small sheet that
/// asks before the exercise leaves the workout, as tall as its content.
/// iOS's glass × closes it, so there is no Cancel; the buttons are the
/// picker's two Delete words, red `.card`s 8 pt apart.
struct RemoveExerciseSheet: View {
  /// The name without its last brackets (`ExerciseCatalog.withoutBrackets`).
  let name: String
  let loggedSets: Int
  /// The exercise is on the workout's template: Delete from template too.
  let onTemplate: Bool
  let remove: (_ alsoTemplate: Bool) -> Void
  @Environment(\.dismiss) private var dismiss
  /// The content's height and the bar's above it: the sheet's detent.
  @State private var contentHeight: CGFloat = 200
  @State private var barHeight: CGFloat = 0

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        // Short (2026-11-26): with "from this workout?" a long name ran off the screen.
        Text("Delete \(name)")
          .font(.lg.weight(.semibold))
          .multilineTextAlignment(.center)
        if loggedSets > 0 {
          Text(loggedSets == 1 ? "1 logged set is deleted too." : "\(loggedSets) logged sets are deleted too.")
            .font(.sm)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.top, 4)
        }
        VStack(spacing: startGap) {
          Button("Delete from workout", role: .destructive) { remove(false) }.buttonStyle(.card)
          if onTemplate {
            Button("Delete from template too", role: .destructive) { remove(true) }.buttonStyle(.card)
          }
        }
        .padding(.top, 20)
      }
      .padding([.horizontal, .bottom], 16)
      .frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
      .frame(maxHeight: .infinity, alignment: .top)
      .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barHeight = $0 }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
      }
      .navigationBarTitleDisplayMode(.inline)
      .containerBackground(Theme.background, for: .navigation)
    }
    .presentationDetents([.height(contentHeight + barHeight)])
  }
}
