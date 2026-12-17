// Insights → Substances and sleep → Alcohol's second result, the alcohol
// during sleep (‰ × h over the first 6 h of sleep, 8a: stacked under
// standard drinks), its clearance line, the none-left / some-left line and
// the night summary's value. The fit's block is shared with standard drinks.
// The logic is in HealthCore AlcoholSleep.swift.
import HealthCore
import SwiftUI

/// A fit's result: the estimate, what it is per, the likely range, how much
/// is your nights (below 90 %) and the chart. The 95 %, the adjustments and
/// n are behind How it's worked out (`SubstancesSleepDetails`, 2026-11-27).
struct DoseFitBlock: View {
  let outcome: DoseOutcome
  let fit: DoseFit
  /// "per standard drink".
  let per: String
  let axis: AxisSpec

  var body: some View {
    let o = outcomeText(outcome)
    VStack(alignment: .leading, spacing: 2) {
      Text(outcomeValue(outcome, fit.effect.estimate)).font(.xl2.bold()).monospacedDigit()
      Text("\(o.label) \(per)").font(.sm.weight(.medium)).foregroundStyle(.secondary)
      Text("Likely \(outcomeValue(outcome, fit.effect.low)) to \(outcomeValue(outcome, fit.effect.high))")
        .font(.sm).foregroundStyle(.secondary).monospacedDigit()
      DataShareLine(share: fit.dataShare)
      DoseChart(
        outcome: outcome, axis: axis, points: fit.points.map { ChartDot(day: $0.day, x: $0.x, y: $0.y, note: nil) },
        line: fit.line)
    }
  }
}

/// A fit's other inputs as shown, bedtime first, then in model order. In
/// the load's result standard drinks are "standard drinks".
func adjustedLabels(_ keys: [String], inLoad: Bool = false) -> [String] {
  (keys.filter { $0 == "bedtime" } + keys.filter { $0 != "bedtime" }).map { k in
    switch k {
    case "load": "alcohol during sleep"
    case "alcohol" where inLoad: "standard drinks"
    default: k
    }
  }
}

/// Below the standard drinks: the alcohol during sleep, or why it isn't there.
struct AlcoholSleepBlock: View {
  let r: DoseResult
  let sexKnown: Bool
  let hasWeight: Bool

  var body: some View {
    Group {
      if r.nights == 0 || r.kind == .none {
        EmptyView()
      } else if let load = r.load {
        VStack(alignment: .leading, spacing: 2) {
          DoseFitBlock(outcome: r.outcome, fit: load.fit, per: "per ‰ × hour of alcohol during sleep", axis: loadAxis)
          if load.clearanceUncertain {
            Text("Depends on how fast you clear alcohol (\(Format.num(AlcoholSleep.rates.first ?? 0, 2))–\(Format.num(AlcoholSleep.rates.last ?? 0, 2)) ‰ an hour): uncertain.")
              .font(.sm).foregroundStyle(.secondary).padding(.top, 2)
          }
        }
      } else if let line = waitingLine {
        Text(line).font(.sm).foregroundStyle(.secondary)
      }
    }
    .padding(.top, 14)
  }

  /// 12 before 10: what's missing says what to do.
  private var waitingLine: String? {
    if !sexKnown { return "Alcohol during sleep needs biological sex assigned at birth (Settings → Profile)." }
    if !hasWeight { return "Alcohol during sleep needs a weigh-in." }
    if case .matched = r.kind { return "Alcohol during sleep is compared from \(Dose.fitNights) nights with alcohol and \(Dose.fitNights) without." }
    return nil
  }
}

private let loadAxis = AxisSpec(
  axis: "alcohol during sleep, ‰ × hours", tick: { Format.num($0, $0.truncatingRemainder(dividingBy: 1) != 0 ? 1 : 0) },
  picked: { "\(Format.num($0, 2)) ‰ × h during sleep" }, domain: nil, fromZero: true, ticks: nil)

/// Under What else differs, on Alcohol.
struct SleepLeftLine: View {
  let left: Confounding.SleepLeft
  var body: some View {
    Text(
      "With alcohol, none left by sleep: \(nightsText(left.none)); some left: \(nightsText(left.some))"
        + (left.tooFew ? ", too few to separate the two" : ""))
  }
}

/// The night summary's Est. alcohol during sleep: nil when there's no waking time to count to.
func alcoholSleepValue(_ a: AlcoholInputs, sexKnown: Bool) -> String? {
  if let s = a.sleep {
    if s.load == 0 { return "none" }
    return "about \(Format.kg(jsRound(s.hours * 2) / 2)) h, \(Format.num(s.load, s.load < 0.1 ? 2 : 1)) ‰ × h"
  }
  if a.bac == nil { return sexKnown ? "needs a weight" : "needs biological sex assigned at birth" }
  return nil
}
