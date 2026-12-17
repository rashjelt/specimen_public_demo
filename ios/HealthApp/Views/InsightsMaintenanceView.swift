// Insights → Food → Maintenance calories (moved out of InsightsView.swift,
// 2026-11-27, when its method went behind How it's worked out).
import HealthCore
import HealthData
import SwiftUI

/// Subject 2: Maintenance calories without activity (resting with its
/// digestion and the learned part), each day's activity on top (2026-11-18;
/// the goal buttons are in Food → Goal only). The ± and the measured 4
/// weeks are behind How it's worked out (less text, 2026-11-27).
struct MaintenanceSubjectView: View {
  let ins: InsightsHome
  @State private var workedOpen = false

  private static let confidence = ["low": "low confidence", "ok": "fair confidence", "good": "good confidence"]

  /// The closed row's answer: the big number.
  static func value(_ ins: InsightsHome) -> String? {
    // Only the number without activity: the measured one includes it.
    ins.maintenance.map { "\(Format.metric(jsRound($0.withoutActivity))) kcal" }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let m = ins.maintenance {
        let total = jsRound(m.withoutActivity)
        InfoLine(open: $workedOpen) {
          (Text(Format.metric(total)).font(.xl3.bold())
            + Text(" kcal/day").font(.base.weight(.semibold)).foregroundStyle(.secondary)
            + Text("  ± \(Format.metric(m.uncertainty))").font(.base.weight(.semibold)).foregroundStyle(.secondary))
            .monospacedDigit()
        }
        Text("+ calories from activity").font(.sm.weight(.medium)).foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 0) {
          part(
            "Resting, with digestion",
            m.resting.from == "profile"
              ? "your profile" : "\(Device(rawValue: m.resting.from)?.label ?? m.resting.from), until your profile is filled in",
            Format.metric(m.restingRow))
          Divider()
          part("Learned from your data", nil, m.updates > 0 ? Format.signed(m.learnedRow, 0) : "—")
          if m.updates == 0, let w = m.weeksToLearn {
            Text(Self.weeksToLearnText(w)).font(.xs).foregroundStyle(.secondary).padding(.bottom, 6)
          }
          Divider()
          part("Activity, with its digestion", m.typicalActive?.source.label ?? "no device data yet", "+ each day's")
        }
        .padding(.top, 4)
      } else {
        InfoLine(open: $workedOpen) {
          Text(
            "Not enough data yet: \(ins.tdee.reason.map { "\($0). " } ?? "")Fill in Settings → Profile for a starting estimate."
          )
          .font(.sm).foregroundStyle(.secondary)
        }
      }
    }
    .workedOutSheet(open: $workedOpen) {
      HowPoints(
        items: (ins.maintenance.map {
          [
            "± \(Format.metric($0.uncertainty)): about a 2 in 3 chance your true maintenance is within this. It narrows as it learns from your data."
          ]
        } ?? ["It then learns from ~\(Energy.windowDays / 7) weeks of food logging (most days) and regular weigh-ins."])
          + (measured.map { [$0] } ?? []))
    }
  }

  /// "Needs about 2 more weeks of food and weight logging."
  static func weeksToLearnText(_ weeks: Int) -> String {
    "Needs about \(weeks) more week\(weeks == 1 ? "" : "s") of food and weight logging."
  }

  /// The 4 weeks measured from food and weight alone.
  private var measured: String? {
    guard case .estimate(let e) = ins.tdee else { return nil }
    return
      "Measured over the last \(e.spanDays) days: ate \(Format.metric(e.avgIntake))/day (\(e.loggedDays) days logged), trend \(Format.signed(e.deltaKg, 1)) kg → \(Format.metric(e.tdee)) kcal/day with activity, \(Self.confidence[e.confidence] ?? e.confidence)."
  }

  /// One part of maintenance: label (with where it comes from) and kcal.
  private func part(_ label: String, _ note: String?, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      (Text(label) + Text(note.map { " (\($0))" } ?? "").font(.xs)).foregroundStyle(.secondary)
      Spacer()
      Text(value).fontWeight(.medium)
    }
    .font(.sm)
    .monospacedDigit()
    .padding(.vertical, 6)
  }
}
