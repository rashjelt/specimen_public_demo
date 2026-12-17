// One exercise's history (step 3):
// volume load and estimated 1RM, this session against the 7-day and
// 8–21-day averages, and the chart of e1RM and the top set per session.
// Under them its equipment and muscles, changed in place
// (ExerciseEditCards, 2026-11-24: no Edit button).
import Charts
import HealthCore
import HealthData
import SwiftUI

struct ExerciseHistoryView: View {
  let session: UserSession
  let exerciseId: String
  @State private var history: ExerciseHistory?
  /// The history's readout stopped before its first value (answer 10a).
  @State private var unreadable = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    CardList {
      if let h = history {
        if h.sessions == 0 {
          Text("No sets logged for this exercise yet.").foregroundStyle(.secondary)
        } else {
          // One card (2026-11-24): volume, e1RM and their chart.
          Section {
            // "both dumbbells" only where the volume counts both (not a goblet squat's one).
            MetricDelta(
              label: Equipment.loadFactor(equipment: h.exercise.equipment, name: h.exercise.name) == 2
                ? "Volume load (kg, both dumbbells)" : "Volume load (kg)",
              comparison: h.volume)
            MetricDelta(label: "Estimated 1RM (kg)", comparison: h.e1rm)
              .listRowSeparator(.hidden, edges: .bottom)
            // No line over the chart: its top axis label sat right under it.
            ExerciseChart(points: h.chart)
              .listRowSeparator(.hidden, edges: .top)
          }
        }
        ExerciseEditCards(session: session, exercise: h.exercise, canDelete: h.canDelete) { dismiss() }
      } else if unreadable {
        Section { UnreadableLine() }
      }
    }
    // The name alone (2026-11-24): Muscles trained below says the muscles;
    // the shared title's gap to the first card.
    .inlineTitle(history?.exercise.name ?? "")
    // With nothing read the title stays empty (answer 5a): no name to show.
    .task {
      if await ReadoutFeed.run(
        session.readouts.exercise(exerciseId), name: "exerciseHistory", hadValue: history != nil, receive: { history = $0 })
      {
        unreadable = true
      }
    }
  }
}

/// The % change arrow and three values: a row of the history's card.
struct MetricDelta: View {
  let label: String
  let comparison: Comparison

  var body: some View {
    VStack(spacing: 8) {
      HStack {
        Text(label).font(.sm.weight(.medium)).foregroundStyle(.secondary)
        Spacer()
        Text("\(arrow) \(Format.pct(comparison.changePct))").font(.sm.weight(.semibold)).foregroundStyle(color)
      }
      HStack {
        cell(Format.metric(comparison.current), "This session", big: true)
        cell(Format.metric(comparison.last7), "7-day avg")
        cell(Format.metric(comparison.prev8to21), "8–21-day avg")
      }
    }
    .monospacedDigit()
  }

  private var arrow: String {
    switch comparison.direction {
    case .up: "▲"
    case .down: "▼"
    case .flat: "▬"
    case nil: ""
    }
  }

  private var color: Color {
    switch comparison.direction {
    case .up: .green
    case .down: .red
    default: .secondary
    }
  }

  private func cell(_ value: String, _ title: String, big: Bool = false) -> some View {
    VStack(spacing: 2) {
      Text(value).font(big ? .lg.weight(.bold) : .base.weight(.semibold))
      Text(title).font(.tiny).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
  }
}

/// e1RM (accent line) and the top set (grey) per session; touch for a session's numbers.
struct ExerciseChart: View {
  @Environment(\.accent) private var accent
  let points: [ExerciseChartPoint]
  @State private var selected: Date?

  var body: some View {
    if points.count < 2 {
      Text("Log a couple of sessions to see your trend.")
        .font(.sm)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    } else {
      let pick = selected.flatMap { s in points.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) } }
      Chart {
        ForEach(points) { p in
          if let e = p.e1rm {
            LineMark(x: .value("Session", p.date), y: .value("Weight", e), series: .value("Series", "e1RM"))
              .foregroundStyle(.tint)
              .lineStyle(StrokeStyle(lineWidth: 2.5))
              .symbol(.circle)
          }
          if let t = p.top {
            LineMark(x: .value("Session", p.date), y: .value("Weight", t), series: .value("Series", "Top set"))
              .foregroundStyle(Color.secondary)
              .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
          }
        }
        if let pick {
          RuleMark(x: .value("Session", pick.date))
            .foregroundStyle(Color(.separator))
            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
              VStack(alignment: .leading, spacing: 2) {
                Text(Format.shortDate(pick.date)).fontWeight(.medium)
                if let e = pick.e1rm { Text("e1RM \(Format.kg(e)) kg").foregroundStyle(.tint) }
                if let t = pick.top { Text("Top set \(Format.kg(t)) kg").foregroundStyle(.secondary) }
              }
              .font(.xs)
              .monospacedDigit()
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .cardBackground(radius: 10)
              .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(.separator)))
            }
        }
      }
      .chartXSelection(value: $selected)
      .chartForegroundStyleScale(["e1RM": accent, "Top set": Color.secondary])
      .chartLegend(position: .bottom)
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 4)) { value in
          AxisValueLabel { if let d = value.as(Date.self) { Text(Format.shortDate(d)) } }
        }
      }
      .frame(height: 220)
    }
  }
}
