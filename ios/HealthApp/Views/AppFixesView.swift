// Insights → What this app fixes (Specimen, 2026-11-12): the first subject, closed
// by default. Static text, each point backed by the How the app works topic
// named beside it. Not a How area: those explain one input each, and this is
// one short list across them.
import SwiftUI

struct AppFixesView: View {
  /// A heading and its points; every part is always shown.
  static let parts: [(title: String, points: [String])] = [
    (
      "Any setup",
      [
        // "One app, data across domains"
        "Training, food, supplements, substances and weight in one app, so the analyses can use them together.",
        // "Insights (Today → Insights)": measured maintenance
        "Maintenance calories measured from your own food logs and weight trend, not only a formula.",
        // "Fiber and micronutrient gaps (Insights)"
        "Micronutrient gaps against the Nordic recommendations, NNR (2023), supplements included. A gap is named only when the labels cover most of what you ate.",
      ]
    ),
    (
      "With Oura",
      [
        // "Gym calories (Gym → the calorie goal)"
        "Gym calories: a strength workout imported to Oura can count several hundred kcal for under an hour. For a workout logged in Gym, the app counts the session from your body weight and the sets you logged instead.",
        // "Calorie goal (Today, Food)": the workouts line; "Gym calories"
        "Apple Watch workouts count once Oura imports them from Apple Health; a strength workout also logged in Gym gets the gym calories fix.",
        // "Calorie goal (Today, Food)"
        "The calorie goal follows the day's activity from the ring, with a correction learned from your food logs and weight trend.",
        // "Training load and readiness", "Deload check (Insights; Gym when it fires)"
        "The readiness note and the deload check compare your HRV with your own normal, leaving out nights after alcohol, or after nicotine, caffeine or another item that affects sleep taken late.",
        // "Night summary (Substances → Recent nights; Today the morning after)"
        "After a night out: your sleep and HRV against your own normal, and the nights until HRV is back.",
        // "Insights (Today → Insights)": Eating before bed; "Substances and sleep (Insights)"
        "Eating before bed and Substances and sleep: what tends to follow on your own nights, with bedtime taken into account.",
      ]
    ),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      ForEach(Self.parts, id: \.title) { part in
        VStack(alignment: .leading, spacing: 6) {
          Text(part.title).font(.sm.weight(.semibold))
          HowPoints(items: part.points)
        }
      }
      Text("Other devices count only through Oura for now.").font(.sm).foregroundStyle(.secondary)
    }
  }
}
