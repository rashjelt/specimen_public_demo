// Two of Insights' subjects: Sleep regularity, ported in the 7a text fix
// (2026-11-09), and Eating before bed, rebuilt on the iPhone only
// (2026-11-12) with Substances and sleep's method (MealTiming,
// docs/meal-timing-plan.md). Micronutrient intake: InsightsNutrientsView.swift.
import Charts
import HealthCore
import HealthData
import SwiftUI

// MARK: - Insights' periods

/// The periods picked on Insights, kept on this phone: Micronutrient
/// intake's, and one for every night comparison (Eating before bed,
/// Substances and sleep). Plain state on Insights saved on change, not
/// @AppStorage: a stored value's change redraws outside the animation, so
/// the period buttons jumped where Food's Day / Week / Month slide
/// (2026-11-27). The keys are the ones @AppStorage used.
enum InsightsPeriod: String {
  case nutrients = "insights.nutrientPeriod"
  case nights = "insights.substancesPeriod"

  var stored: Int { UserDefaults.standard.object(forKey: rawValue) as? Int ?? (self == .nutrients ? 7 : 180) }
}

/// Saves Insights' periods when they change (`InsightsPeriod`).
struct KeptPeriods: ViewModifier {
  let nutrients: Int
  let nights: Int

  func body(content: Content) -> some View {
    content
      .onChange(of: nutrients) { UserDefaults.standard.set(nutrients, forKey: InsightsPeriod.nutrients.rawValue) }
      .onChange(of: nights) { UserDefaults.standard.set(nights, forKey: InsightsPeriod.nights.rawValue) }
  }
}

// MARK: - Sleep regularity

struct SleepRegularityView: View {
  @Environment(\.accent) private var accent
  let regularity: InsightsRegularity
  let ouraConnected: Bool
  @State private var selected: String?
  @State private var workedOpen = false

  private static let bandNote: [SdBand: String] = [
    .le30: "very regular", .b31_60: "fairly regular", .b61_90: "irregular", .gt90: "very irregular",
  ]

  var body: some View {
    let chart = regularity.chart
    let sources = chart.reduce(into: [Device]()) { if !$0.contains($1.source) { $0.append($1.source) } }
    VStack(alignment: .leading, spacing: 6) {
      if let r = regularity.result {
        // In words, without the approximate regularity index (2026-11-18).
        InfoLine(open: $workedOpen) {
          (Text("Falling asleep varies by about \(Format.num(r.onsetSd, 0)) min").font(.lg.weight(.semibold))
            + Text(" (\(Self.bandNote[r.band] ?? ""))").font(.sm.weight(.medium)).foregroundStyle(.secondary))
            .monospacedDigit()
        }
        Text(
          "Usually asleep \(Format.minutesClock(r.avgOnset))–\(Format.minutesClock(r.avgWake)), wake time varies by about \(Format.num(r.wakeSd, 0)) min, \(r.nights) nights"
        )
        .font(.sm).foregroundStyle(.secondary).monospacedDigit()
        if !r.lateNights.isEmpty {
          lateNightsText(r).font(.sm).monospacedDigit().padding(.top, 4)
        }
      } else {
        InfoLine(open: $workedOpen) {
          Text(
            Today.needsSleepText(oura: ouraConnected, what: "Sleep regularity (\(SleepRegularity.minNights) of the last \(SleepRegularity.windowDays) nights)")
          )
          .font(.sm).foregroundStyle(.secondary)
        }
      }
      if chart.count >= 3 {
        regularityChart(chart).padding(.top, 6)
      }
      // Where the nights come from, a footnote under the chart (2026-11-27).
      if !sources.isEmpty {
        Text(sources.map(\.label).joined(separator: " + ")).font(.xs).foregroundStyle(.secondary)
      }
    }
    // The method behind the ⓘ (less text, 2026-11-27).
    .workedOutSheet(open: $workedOpen) {
      HowPoints(
        items: [
          "How much the time you fall asleep (bedtime plus the time it took) and your wake time vary: the standard deviation over the last \(SleepRegularity.windowDays) nights.",
          "Nights falling asleep or waking more than \(offHours) h off your usual time count as late nights; while they're occasional (≤ 1 in \(Format.num(1 / SleepRegularity.occasionalShare, 0))) they're shown separately so one party doesn't define your rhythm.",
        ] + (regularity.result.flatMap { includingLateNights($0) }.map { [$0] } ?? []) + [
          "Bands follow a study where a 7-day spread in when people fell asleep over 90 min went with about twice the cardiovascular risk of ≤ 30 min (Huang 2020).",
          "The chart shows each night's time in bed, bedtime to wake.",
        ])
    }
  }

  private func lateNightsText(_ r: Regularity) -> Text {
    let n = r.lateNights.count
    if r.lateNightsFrequent {
      return Text("\(n) of \(r.nights) nights were more than \(offHours) h off your usual times, so they count above.")
    }
    let list = r.lateNights.map { l in
      "\(Format.dayMonth(l.day)) asleep \(Timestamp.parse(l.onset).map { Format.clock($0) } ?? "")"
    }.joined(separator: ", ")
    return Text("\(n == 1 ? "1 late night" : "\(n) late nights") left out: \(list).")
  }

  private var offHours: String { Format.num(SleepRegularity.offMin / 60, 0) }

  /// The occasional late nights' effect, behind How it's worked out.
  private func includingLateNights(_ r: Regularity) -> String? {
    let n = r.lateNights.count
    guard n > 0, !r.lateNightsFrequent else { return nil }
    return
      "Including the \(n == 1 ? "late night" : "\(n) late nights"): falling asleep varies by about \(Format.num(r.onsetSdAll, 0)) min, wake time by about \(Format.num(r.wakeSdAll, 0)) min."
  }

  /// Floating bars from bedtime to wake time; y = minutes from midnight (evening negative), earliest at the top.
  private func regularityChart(_ chart: [InsightsRegularity.Bar]) -> some View {
    let lo = (chart.map(\.bed).min() ?? 0) - 30
    let hi = (chart.map(\.wake).max() ?? 0) + 30
    let picked = selected.flatMap { s in chart.first { $0.day == s } }
    return VStack(alignment: .leading, spacing: 4) {
      Text(picked.map { "Night to \(Format.dayLabel($0.day)): \(Format.minutesClock($0.bed))–\(Format.minutesClock($0.wake))" } ?? " ")
        .font(.xs).foregroundStyle(.secondary).monospacedDigit()
        .accessibilityHidden(picked == nil)
      Chart(chart) { b in
        BarMark(x: .value("Night", b.day), yStart: .value("Bed", b.bed), yEnd: .value("Wake", b.wake))
          .clipShape(RoundedRectangle(cornerRadius: 3))
          .foregroundStyle(accent.opacity(0.75))
          .accessibilityLabel("Night to \(Format.dayLabel(b.day))")
          .accessibilityValue("\(Format.minutesClock(b.bed))–\(Format.minutesClock(b.wake))")
      }
      // Reversed axis (earliest at the top) as [hi, lo]: a hi...lo range traps at run time.
      .chartYScale(domain: [hi, lo])
      .chartYAxis {
        AxisMarks(position: .leading, values: Array(stride(from: (lo / 120).rounded(.up) * 120, through: hi, by: 120))) {
          val in
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
          AxisValueLabel {
            if let v = val.as(Double.self) { Text(Format.minutesClock(v)).monospacedDigit() }
          }
        }
      }
      .chartXAxis {
        // About 5 dates, counted from the latest night (a category axis labels every bar otherwise).
        let step = max(1, Int((Double(chart.count) / 5).rounded(.up)))
        let shown = Set(chart.indices.filter { (chart.count - 1 - $0) % step == 0 }.map { chart[$0].day })
        AxisMarks { val in
          if let d = val.as(String.self), shown.contains(d) {
            AxisValueLabel { Text(Format.dayMonth(d)).font(.xs) }
          }
        }
      }
      .chartXSelection(value: $selected)
      .frame(height: 176)
    }
  }
}

// MARK: - Eating before bed (Specimen, 2026-11-12: Substances and sleep's method)

/// Early against late last meal, in whole hours (`MealTiming.splitMin`).
private let splitHours = Format.num(MealTiming.splitMin / 60, 0)

/// Late (under 3 h from the last meal to bed) against early nights, each
/// against your normal: matched nights first, the fit per hour from 5 and 5.
struct MealSleepSubjectView: View {
  let dose: DoseData
  @State private var outcome: DoseOutcome = .hrv
  /// One period for every night comparison (Substances and sleep's), Insights' (`InsightsPeriod`).
  @Binding var periodDays: Int
  /// How it's worked out's sheet, kept by Insights: this view sits inside the List row (`LaterValue`).
  @Binding var workedOpen: Bool

  var body: some View {
    let today = FoodDay.dayKey(Date())
    let nights = Dose.inPeriod(dose.nights, today: today, days: periodDays)
    let r = MealTiming.response(nights, outcome, .phone(dose.caffeineLevel))
    let protein = MealTiming.protein(nights, proteinByDay: dose.proteinByDay, targetG: dose.proteinTargetG)
    let first = nights.first { $0.mealGapMin != nil }?.day
    let periodStart = FoodDay.addDays(today, 1 - periodDays)
    VStack(alignment: .leading, spacing: 4) {
      OutcomeChips(current: outcome, info: $workedOpen) { outcome = $0 }
      WebSegmented(selection: $periodDays, options: SubstancesSleepCard.periods, inCard: true)
        .padding(.top, 10)
        .accessibilityIdentifier("insights.mealSleepPeriod")

      MealSleepResult(r: r)
      if let p = protein, p.early + p.late > 0 {
        Text(
          "Protein target met: \(Self.days(p.earlyMet, p.early)) with an early last meal, \(Self.days(p.lateMet, p.late)) with a late one."
        )
        .font(.sm).foregroundStyle(.secondary).monospacedDigit().padding(.top, 8)
      }
      // The source, and the first night only when it's inside the period: a
      // footnote under the chart (2026-11-27); the method behind the ⓘ.
      if let source = r.source {
        Text(source.label + (first.flatMap { $0 >= periodStart ? ", since \(Format.dayLabel($0))" : nil } ?? ""))
          .font(.xs).foregroundStyle(.secondary).padding(.top, 8)
      }
    }
    .workedOutSheet(open: $workedOpen) { HowPoints(items: notes(r)) }
  }

  /// The method: what's compared, the fit's details, what's left out, and what it can't show.
  private func notes(_ r: MealTimingResult) -> [String] {
    var out = ["Nights with a timed last meal, each against your normal. Early: the last meal \(splitHours) h or more before bed; late: under \(splitHours) h."]
    if case .regression(let f) = r.kind {
      out.append(
        "Likely: the 95 % range"
          + (f.adjustedFor.isEmpty
            ? "" : ", adjusted for \(listText(f.adjustedFor.map { $0 == "caffeine" ? "caffeine left" : "bedtime" }))")
          + "; n = \(f.n) nights, \(r.late) with a late last meal.")
    }
    if r.leftOut > 0 {
      out.append("\(nightsText(r.leftOut)) with a night out, alcohol, nicotine or other substance that affects sleep left out.")
    }
    out.append(
      "Late meals often come with late nights, alcohol or stress, so these numbers show what tends to happen on your nights with a late last meal. They can't prove the meal caused it."
    )
    return out
  }

  /// "4 of 6 days", "1 of 1 day".
  private static func days(_ met: Int, _ n: Int) -> String { "\(met) of \(n) day\(n == 1 ? "" : "s")" }
}

private struct MealSleepResult: View {
  let r: MealTimingResult
  private static let late = "with the last meal under \(splitHours) h before bed"
  private static let axis = AxisSpec(
    axis: "hours from the last meal to bed", tick: { "\(Format.num($0, 0)) h" },
    picked: { "\(Format.num($0, 1)) h from the last meal to bed" }, domain: nil, fromZero: true, ticks: nil)

  var body: some View {
    let o = outcomeText(r.outcome)
    Group {
      if r.nights == 0 {
        Text(
          "No nights with a timed last meal and \(o.label) against your normal yet. It needs meals logged as you eat them and sleep from Oura."
        )
        .font(.sm).foregroundStyle(.secondary)
      } else {
        switch r.kind {
        case .none:
          Text(
            "\(nightsText(r.late)) \(Self.late), \(nightsText(r.early)) with \(splitHours) h or more. It needs nights of both to compare."
          )
          .font(.sm).foregroundStyle(.secondary).monospacedDigit()
        case .matched(let m):
          VStack(alignment: .leading, spacing: 2) {
            if let mean = m.meanDiff, let lo = m.minDiff, let hi = m.maxDiff {
              Headline(outcomeValue(r.outcome, mean), "\(o.label) vs matched nights")
              Text(
                "\(nightsText(m.points.count)) \(Self.late) vs \(m.matchedClean) matched night\(m.matchedClean == 1 ? "" : "s") with \(splitHours) h or more, range \(outcomeValue(r.outcome, lo)) to \(outcomeValue(r.outcome, hi))"
                  + (m.unmatched > 0 ? ", \(m.unmatched) without a matched night" : "")
              )
              .font(.sm).foregroundStyle(.secondary).monospacedDigit()
            } else {
              Text(
                "\(nightsText(m.unmatched)) \(Self.late), none with a matched night yet (a night with \(splitHours) h or more in this period, in bed within \(Format.num(Dose.phoneMatchBedtimeMin / 60, 0)) hours of the same time)."
              )
              .font(.sm).foregroundStyle(.secondary)
            }
            if !m.points.isEmpty {
              DoseChart(
                outcome: r.outcome, axis: Self.axis,
                points: m.points.map { ChartDot(day: $0.day, x: $0.x, y: $0.y, note: "vs \(nightsText($0.matches ?? 0))") },
                line: nil)
            }
          }
        case .regression(let f):
          VStack(alignment: .leading, spacing: 2) {
            Text(outcomeValue(r.outcome, f.effect.estimate)).font(.xl2.bold()).monospacedDigit()
            Text("\(o.label) per hour between the last meal and bed").font(.sm.weight(.medium)).foregroundStyle(.secondary)
            // The 95 %, the adjustments and n behind How it's worked out (2026-11-27).
            Text("Likely \(outcomeValue(r.outcome, f.effect.low)) to \(outcomeValue(r.outcome, f.effect.high))")
              .font(.sm).foregroundStyle(.secondary).monospacedDigit()
            DataShareLine(share: f.dataShare)
            DoseChart(
              outcome: r.outcome, axis: Self.axis, points: f.points.map { ChartDot(day: $0.day, x: $0.x, y: $0.y, note: nil) },
              line: f.line)
          }
        }
      }
    }
    .padding(.top, 10)
  }
}
