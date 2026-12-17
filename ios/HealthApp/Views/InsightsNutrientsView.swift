// Insights' Micronutrient intake, ported in the 7a text fix (2026-11-09),
// with periods since 2026-11-11; the met rows folded since step 4B (16a,
// 2026-11-24), no answer line since 2026-11-27. Moved out of
// InsightsSleepAndNutrientsViews.swift to keep both files under 400 lines.
import HealthCore
import HealthData
import SwiftUI

/// Reads the period picked when the subject opens (a year of meals takes a moment).
/// Micronutrient intake's readout, read with the Insights page (not when the
/// card opens), so the card opens at its full height instead of growing
/// from "Working it out" (2026-11-16). A new period keeps the last numbers,
/// with their own period in the text, until its numbers arrive.
struct NutrientIntakeReader: ViewModifier {
  let session: UserSession
  @Binding var periodDays: Int
  @Binding var loaded: (period: Int, value: InsightsNutrients)?
  /// It stopped before any numbers came (answer 10a).
  @Binding var unreadable: Bool

  func body(content: Content) -> some View {
    content.task(id: periodDays) {
      let period = NutrientGaps.period(periodDays)
      if period != periodDays { periodDays = period }
      let values = session.readouts.nutrientIntake(days: period)
      if await ReadoutFeed.run(values, name: "nutrients", hadValue: loaded != nil, receive: { loaded = (period, $0) }) {
        unreadable = true
      }
    }
  }
}

struct NutrientGapsView: View {
  /// nil while it's worked out; with the period it was worked out for (it
  /// stays while another loads). A binding, not a copy: Insights builds this
  /// row from a closure `Observed` kept from before the numbers arrived, and
  /// a copy there stayed nil, "Working it out…" for 12 s (2026-11-27).
  @Binding var loaded: (period: Int, value: InsightsNutrients)?
  @Binding var periodDays: Int
  /// A binding too, for the same reason as `loaded`.
  @Binding var unreadable: Bool
  @State private var metOpen = false
  @State private var workedOpen = false

  var body: some View {
    let nutrients = loaded?.value
    let shownPeriod = loaded?.period
    VStack(alignment: .leading, spacing: 8) {
      WebSegmented(selection: $periodDays, options: NutrientGaps.periods.map { ($0.days, $0.label) }, inCard: true)
        .accessibilityIdentifier("insights.nutrientPeriod")
      switch nutrients {
      case nil:
        if unreadable { UnreadableLine() } else { WorkingItOut() }
      case .notReady(let reason):
        InfoLine(open: $workedOpen) { Text(reason).font(.sm).foregroundStyle(.secondary) }
          .padding(.top, 4)
      case .ok(let days, _, let gaps, let withSupplements):
        let s = NutrientGaps.summary(gaps)
        let period = shownPeriod ?? periodDays
        // The rows that need attention, the met ones folded (16a,
        // 2026-11-24); no answer line over them, the rows say it (2026-11-27).
        // The ⓘ by the days line: the period control above runs the card's full width.
        InfoLine(open: $workedOpen) {
          Text("\(days) of \(period) days logged").font(.sm).foregroundStyle(.secondary).monospacedDigit()
        }
        // 4 more: the ⓘ's tap area reaches 11 pt up and took the bottom of "Year" (Neon, 2026-11-27).
        .padding(.top, 4)
        VStack(spacing: 0) {
          ForEach(Array(s.attention.enumerated()), id: \.element.id) { i, g in
            if i > 0 { Divider() }
            GapRow(g: g)
          }
          if !s.met.isEmpty {
            if !s.attention.isEmpty { Divider() }
            metOpener(s.metTitle)
            if metOpen {
              // One view: a transition on the ForEach itself didn't apply.
              // Seen 2026-11-26: the rows still show at once here, no fade.
              VStack(spacing: 0) {
                ForEach(s.met) { g in
                  Divider()
                  GapRow(g: g)
                }
              }
              .transition(Motion.appear)
            }
          }
          if withSupplements {
            Divider()
            Text("Includes micronutrients from supplements")
              .font(.xs).foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.top, 6)
          }
        }
      }
    }
    // On the card, not on one state's line: not ready has the ⓘ too (2026-11-27).
    .workedOutSheet(open: $workedOpen) {
      HowPoints(items: notes(nutrients, period: shownPeriod ?? periodDays))
    }
  }

  /// "19 targets met", opening the met rows in place.
  private func metOpener(_ title: String) -> some View {
    Button {
      // No animation: the met rows open inside this row (Motion.appear).
      metOpen.toggle()
    } label: {
      HStack(spacing: 8) {
        Text(title).font(.sm).foregroundStyle(.primary)
        Spacer(minLength: 4)
        Chevron(open: metOpen)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(metOpen ? .isSelected : [])
  }

  /// What's averaged, over which days, against what (plain words, the
  /// user's ask, 2026-11-19), then one point per note; "Not enough data"
  /// only when a row says it. Not ready: the points that hold without numbers.
  private func notes(_ nutrients: InsightsNutrients?, period: Int) -> [String] {
    var days: Int?
    var avgKcal = 0.0
    var gaps: [NutrientGap] = []
    if case .ok(let d, let kcal, let g, _) = nutrients { (days, avgKcal, gaps) = (d, kcal, g) }
    let logged =
      days.map { "the \($0 == 1 ? "1 day" : "\($0) days") with food logged in the last \(NutrientGaps.periodText(period)) (\(Format.metric(avgKcal)) kcal a day)" }
      ?? "the days with food logged in the last \(NutrientGaps.periodText(period))"
    return [
      "Average per day over \(logged), compared with the Nordic Nutrition Recommendations (NNR 2023) for your age and sex.",
      "RI: recommended intake. Enough for almost everyone.",
      "AI: adequate intake. Where research can't yet set an RI, this is the amount healthy people usually eat. Eating less isn't necessarily too little.",
      "Clear gap: under \(Format.num(NutrientGaps.clearGapBelow * 100, 0)) % of the target.",
    ]
      + (gaps.contains { $0.status == .unknown }
        ? [
          "Not enough data: less than \(Format.num(NutrientGaps.minCoverage * 100, 0)) % of your calories came from foods that list this nutrient. A missing value counts as unknown, not zero."
        ] : [])
      + [
        "Fiber, thiamin and niacin targets grow with the amount of calories you eat.",
        "Where a label lists salt instead of sodium, sodium is salt ÷ \(Format.kg(Micros.saltPerSodium)).",
      ]
      // A nutrient's own note, here rather than under its row (less text, 2026-11-27).
      + gaps.compactMap { g in g.kind == .limit ? nil : g.note.map { "\(g.name): \($0)" } }
  }
}

/// One nutrient: name and kind, average / target, and its status.
private struct GapRow: View {
  @Environment(\.accent) private var accent
  let g: NutrientGap

  var body: some View {
    let atLeast = g.coverage < NutrientGaps.minCoverage && g.status != .met && g.status != .over ? "≥ " : ""
    let status: String =
      if g.aboveUpper != nil {
        "above upper level"
      } else {
        switch g.status {
        case .below: "\(Format.num(g.pct, 0)) %"
        case .over: "over limit"
        case .met: "✓"
        case .unknown: "not enough data"
        }
      }
    // 80–99 % of a target is shown in grey, not as a clear gap (2026-11-18).
    let statusColor: Color =
      g.aboveUpper != nil || NutrientGaps.isClearGap(g)
      ? accent : g.status == .met ? .protein : .secondary
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        // A limit's "limit" in red says it's a ceiling, not a target (2026-11-19).
        (Text(g.name)
          + Text(" \(g.kind.rawValue)").font(.tiny).foregroundStyle(g.kind == .limit ? Color.red : Color.secondary))
          .lineLimit(1)
        Spacer(minLength: 4)
        (Text("\(atLeast)\(Format.amount(g.avg)) / \(g.kind == .limit ? "≤ " : "")\(Format.amount(g.target)) \(g.unit)")
          + Text("  \(status)").font(.xs.weight(.medium)).foregroundStyle(statusColor))
          .layoutPriority(1)
      }
      .font(.sm)
      .monospacedDigit()
      if let u = g.aboveUpper {
        // Neutral words only: "Above EFSA's upper level for vitamin D (100 µg a day)."
        Text(
          "Above EFSA's upper level for \(g.name.prefix(1).lowercased())\(g.name.dropFirst())\(u.scope == .supplements ? " from supplements" : "") (\(Format.amount(u.amount)) \(g.unit) a day)."
        )
        .font(.xs).foregroundStyle(.secondary).monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
      }
      // A nutrient's note is under How it's worked out (2026-11-27); a
      // limit's ("Limit, not a target …") is said by its red "limit" and the
      // salt line, and HealthCore keeps it (the fixtures have it).
    }
    .padding(.vertical, 6)
  }
}
