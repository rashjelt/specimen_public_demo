// Food → Goals' breakdown (FoodGoalViews.swift): how a day's goal is made,
// row by row, with the activity's parts opening below it.
import HealthCore
import HealthData
import SwiftUI

struct GoalBreakdown: View {
  let home: FoodHome
  let day: String
  @State private var partsOpen = false

  var body: some View {
    let isToday = day == home.today
    let title = isToday ? "Today's goal" : "Goal for \(Format.dayLabel(day))"
    let goal = home.goal.dayGoal(day)
    Section(title) {
      if let goal, let m = home.goal.maintenance {
        // Digestion isn't a row of its own (2026-11-18): resting carries
        // its digestion (as on Insights), activity its own, and the deficit
        // is how much less to eat (`Energy.goalRows`).
        let r = Energy.goalRows(goal, m)
        // What you'd burn eating the goal (a past day's line compares to it).
        let burn = goal.total + goal.deficit
        row(
          "Resting, with digestion",
          note: m.resting.from == "profile" ? "your profile" : "\(deviceLabel(m.resting.from)), until your profile is filled in",
          Format.metric(r.resting))
        row("Learned from your data", m.updates > 0 ? Format.signed(r.learned, 0) : "—")
        if m.updates == 0, let w = m.weeksToLearn {
          Text(MaintenanceSubjectView.weeksToLearnText(w)).font(.xs).foregroundStyle(.secondary)
        }
        activityRow(
          isToday ? "Activity so far, with its digestion" : "Activity, with its digestion", "+\(Format.metric(r.activity))",
          parts: Energy.activityParts(home.goal.activity(on: day), goal: goal, rowKcal: r.activity))
        // A past day the ring was worn under 80 % (the rule of 2026-11-18).
        if !isToday, let w = home.goal.activity(on: day)?.wear, w.tooShort {
          Text(w.note).font(.xs).foregroundStyle(.secondary).monospacedDigit()
        }
        row(isToday ? "Maintenance today" : "Maintenance", Format.metric(r.maintenance), strong: true)
        switch Energy.GoalDirection(deficit: goal.deficit) {
        case .deficit:
          row(
            "Deficit", note: "a \(Format.metric(goal.deficit)) kcal deficit; eating less digests less",
            "−\(Format.metric(r.eatLess))")
        case .maintain: row("Maintain", note: "maintenance", "")
        case .surplus:
          row(
            "Surplus", note: "a \(Format.metric(-goal.deficit)) kcal surplus; eating more digests more",
            "+\(Format.metric(-r.eatLess))")
        }
        row(isToday ? "Today's goal" : "Goal", "\(Format.metric(goal.total)) kcal", strong: true)
        // A past day: what was eaten sets its digestion (a fast has none).
        if !isToday, let eaten = home.goal.intakeByDay[day], let real = home.goal.burn(on: day), abs(real - burn) >= 10 {
          Text("You ate \(Format.metric(eaten)) kcal, so you burned about \(Format.metric(real)) (digestion follows what you eat).")
            .font(.xs)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        if isToday, let b = home.goal.balance, b.days >= 3 {
          Text("Last \(b.days) days: eaten \(Format.metric(b.eaten)), burned \(Format.metric(b.burned)) kcal/day")
            .font(.xs)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
      } else if let goal {
        LabeledContent("Goal") { Text("\(Format.metric(goal.total)) kcal").fontWeight(.bold).monospacedDigit() }
        Text("Your fixed daily calories, until maintenance can be estimated (fill in Settings → Profile).")
          .font(.sm)
          .foregroundStyle(.secondary)
      } else {
        Text("Fill in Settings → Profile (or connect a device), or set fixed daily calories below.")
          .font(.sm)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func deviceLabel(_ raw: String) -> String { Device(rawValue: raw)?.label ?? raw }

  /// The Activity row; with parts, it opens them below (2026-11-21).
  @ViewBuilder private func activityRow(_ label: String, _ value: String, parts: [Energy.ActivityPart]) -> some View {
    if parts.isEmpty {
      row(label, note: source, value)
    } else {
      Button {
        Motion.toggle($partsOpen)
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          row(label, note: source, value)
          Chevron(open: partsOpen)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if partsOpen {
        ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
          HStack(alignment: .firstTextBaseline) {
            Text(p.label).foregroundStyle(.secondary)
            Spacer()
            Text(i == 0 ? Format.metric(p.kcal) : Format.signed(p.kcal, 0)).monospacedDigit()
          }
          .font(.sm)
        }
      }
    }
  }

  private var source: String {
    guard let a = home.goal.activity(on: day) else { return "no device data yet" }
    var parts = [a.source.label + (a.asOf.flatMap(Timestamp.parse).map { " \(Format.clock($0))" } ?? "")]
    if a.gym != nil { parts.append("calories from your logged gym session") }
    return parts.joined(separator: ", ")
  }

  private func row(_ label: String, note: String? = nil, _ value: String, strong: Bool = false) -> some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 2) {
        Text(label).fontWeight(strong ? .semibold : .regular)
        if let note { Text(note).font(.xs).foregroundStyle(.secondary) }
      }
      Spacer()
      Text(value).fontWeight(strong ? .semibold : .medium).monospacedDigit()
    }
  }
}
