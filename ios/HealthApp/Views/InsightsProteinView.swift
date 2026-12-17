// Insights → Food → Protein per meal: the 14 days' bars with the aim's
// dashed line and its number (moved out of InsightsView.swift with the
// line, UI patterns step 4B, 2026-11-24).
import HealthCore
import HealthData
import SwiftUI

/// Protein per meal over the last 14 food days.
struct ProteinSubjectView: View {
  let protein: InsightsProtein?

  private static let chartHeight = 64.0

  var body: some View {
    if let p = protein {
      let maxMeals = max(4, p.days.map(\.meals).max() ?? 4)
      let aim = Nutrition.proteinMealsPerDay
      // The aim's line, from the bars' bottom (your line at 3, 2026-11-24).
      let lineY = Double(aim.low) / Double(maxMeals) * Self.chartHeight
      VStack(alignment: .leading, spacing: 4) {
        Text(
          "Meals with \(Format.metric(p.thresholdG)) g protein or more (\(Format.num(Nutrition.proteinPerMealGPerKg, 1)) g/kg). Aim for \(aim.low)–\(aim.high) a day, spread out."
        )
        .font(.sm).foregroundStyle(.secondary).monospacedDigit()
        (Text(p.avgAdequate.map { Format.num($0, 1) } ?? "—").font(.xl2.bold())
          + Text(" per day (last \(Insights.proteinDays) days)").font(.sm.weight(.medium)).foregroundStyle(.secondary))
          .monospacedDigit()
        HStack(alignment: .top, spacing: 4) {
          // The line's number in its own column, its centre on the line.
          Text("\(aim.low)")
            .font(.tiny).foregroundStyle(.secondary).monospacedDigit()
            .alignmentGuide(.bottom) { d in d[VerticalAlignment.center] + lineY }
            .frame(height: Self.chartHeight, alignment: .bottom)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            bars(p, maxMeals: maxMeals)
              .overlay(alignment: .bottom) {
                HorizontalLine()
                  .stroke(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                  .frame(height: 1)
                  .alignmentGuide(.bottom) { d in d[VerticalAlignment.center] + lineY }
                  .accessibilityHidden(true)
              }
            // Under the bars only, so the dates start where the bars do.
            if let first = p.days.first, let last = p.days.last {
              HStack {
                Text(Format.dayMonth(first.day))
                Spacer()
                Text(Format.dayMonth(last.day))
              }
              .font(.tiny).foregroundStyle(.secondary).monospacedDigit()
            }
          }
        }
        .padding(.top, 8)
        // No "Green: meals with … g or more." (user, 2026-11-27): the line on top says it.
        Text("Meals within an hour count as one.")
          .font(.xs).foregroundStyle(.secondary)
      }
    } else {
      Text("Log a weigh-in so protein per meal can be judged per kg.")
        .font(.sm).foregroundStyle(.secondary)
    }
  }

  /// A bar a day: its meals in grey, those with enough protein in green.
  private func bars(_ p: InsightsProtein, maxMeals: Int) -> some View {
    HStack(alignment: .bottom, spacing: 4) {
      ForEach(p.days) { d in
        let barH = max(0.04, Double(d.meals) / Double(maxMeals)) * Self.chartHeight
        ZStack(alignment: .bottom) {
          Rectangle().fill(Theme.background)
          if d.meals > 0 {
            Rectangle().fill(Color.protein).frame(height: barH * Double(d.adequate) / Double(d.meals))
          }
        }
        .frame(height: barH)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("\(Format.dayLabel(d.day)): \(d.adequate)/\(d.meals)")
      }
    }
    .frame(height: Self.chartHeight, alignment: .bottom)
  }
}

/// A line across its frame at mid-height (a chart's dashed aim line).
/// `nonisolated`: the app's views default to the main actor, Shape doesn't.
nonisolated struct HorizontalLine: Shape {
  func path(in rect: CGRect) -> Path {
    Path { p in
      p.move(to: CGPoint(x: rect.minX, y: rect.midY))
      p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
    }
  }
}
