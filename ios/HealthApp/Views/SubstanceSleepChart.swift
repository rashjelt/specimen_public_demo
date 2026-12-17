// Insights → Substances and sleep's texts and chart (SubstancesSleepView.swift
// has the card and its axes): how a substance, an outcome and a night read,
// and the chart of the nights (tap a dot).
import Charts
import HealthCore
import HealthData
import SwiftUI

struct SubstanceText {
  let label, name, nights, axis, per: String
  let dose: (Double) -> String
}

func substanceText(_ s: DoseSubstance) -> SubstanceText {
  switch s {
  case .alcohol:
    SubstanceText(
      label: "Alcohol", name: "Alcohol", nights: "with alcohol", axis: "standard drinks", per: "per standard drink",
      dose: { "\(Format.num($0, 1)) standard drinks" })
  case .nicotine:
    SubstanceText(
      label: "Nicotine", name: "Nicotine", nights: "with nicotine", axis: "nicotine (cigarettes, pouches, vape sessions)",
      per: "per unit of nicotine", dose: { "\(Format.kg($0)) nicotine" })
  case .caffeine:
    SubstanceText(
      label: "Caffeine", name: "Late caffeine", nights: "with late caffeine", axis: "caffeine left at sleep onset, mg",
      per: "per 100 mg of caffeine left at sleep onset", dose: { "\(Format.num($0, 0)) mg caffeine left" })
  }
}

func outcomeText(_ o: DoseOutcome) -> (label: String, unit: String, decimals: Int) {
  switch o {
  case .hrv: ("HRV", "%", 0)
  case .hr: ("Heart rate", "bpm", 1)
  case .deep: ("Deep sleep", "min", 0)
  case .rem: ("REM sleep", "min", 0)
  case .latency: ("Time to fall asleep", "min", 0)
  case .efficiency: ("Efficiency", "% points", 1)
  case .readiness: ("Readiness", "points", 0)
  case .steps: ("Next-day steps", "steps", 0)
  case .kcal: ("Next-day calories", "kcal", 0)
  }
}

func against(_ o: DoseOutcome) -> String { o.isNextDay ? "your usual days" : "your normal" }
/// "−12 %", "+1.5 bpm".
func outcomeValue(_ o: DoseOutcome, _ v: Double) -> String { "\(Format.signed(v, outcomeText(o).decimals)) \(outcomeText(o).unit)" }
func nightsText(_ k: Int) -> String { "\(k) night\(k == 1 ? "" : "s")" }
/// "a", "a and b", "a, b and c".
func listText(_ xs: [String]) -> String {
  xs.count <= 1 ? (xs.first ?? "") : "\(xs.dropLast().joined(separator: ", ")) and \(xs.last!)"
}

// MARK: Chart

struct ChartDot: Identifiable {
  let day: String
  let x: Double
  let y: Double
  let note: String?
  var id: String { day }
}

/// The chart's x axis: what it shows and how a tick and a picked night read.
struct AxisSpec {
  let axis: String
  let tick: (Double) -> String
  let picked: (Double) -> String?
  /// Nil: from the data.
  let domain: ClosedRange<Double>?
  let fromZero: Bool
  let ticks: [Double]?
}

struct DoseChart: View {
  @Environment(\.accent) private var accent
  let outcome: DoseOutcome
  let axis: AxisSpec
  let points: [ChartDot]
  let line: [DoseLinePoint]?
  @State private var picked: ChartDot?

  var body: some View {
    // Finite values only: `lo...hi` traps on NaN.
    let xs = (points.map(\.x) + (line?.map(\.x) ?? [])).filter(\.isFinite)
    let lo = axis.domain?.lowerBound ?? (axis.fromZero ? 0 : xs.min() ?? 0)
    let hi = axis.domain?.upperBound ?? max(xs.max() ?? 1, lo + 1e-9)
    VStack(alignment: .leading, spacing: 4) {
      Chart {
        RuleMark(y: .value("Zero", 0)).foregroundStyle(.secondary.opacity(0.6))
        if let line {
          ForEach(Array(line.enumerated()), id: \.offset) { _, l in
            AreaMark(x: .value("x", l.x), yStart: .value("low", l.low), yEnd: .value("high", l.high))
              .foregroundStyle(accent.opacity(0.15))
          }
          ForEach(Array(line.enumerated()), id: \.offset) { _, l in
            LineMark(x: .value("x", l.x), y: .value("fit", l.fit), series: .value("s", "fit"))
              .foregroundStyle(accent)
              .lineStyle(StrokeStyle(lineWidth: 2))
          }
        }
        ForEach(points) { p in
          PointMark(x: .value("x", p.x), y: .value("y", p.y))
            .symbolSize(40)
            .foregroundStyle(.primary.opacity(0.45))
        }
        if let picked {
          PointMark(x: .value("x", picked.x), y: .value("y", picked.y))
            .symbol(Circle().strokeBorder(lineWidth: 2))
            .symbolSize(150)
            .foregroundStyle(accent)
        }
      }
      // Padding so the dots at either end aren't cut by the plot's edge.
      .chartXScale(domain: lo...hi, range: .plotDimension(padding: 8))
      .chartXAxis {
        if let ticks = axis.ticks {
          AxisMarks(values: ticks) { v in
            AxisGridLine()
            AxisValueLabel { Text(v.as(Double.self).map(axis.tick) ?? "") }
          }
        } else {
          AxisMarks(values: .automatic(desiredCount: 5)) { v in
            AxisGridLine()
            AxisValueLabel { Text(v.as(Double.self).map(axis.tick) ?? "") }
          }
        }
      }
      .chartYAxis {
        AxisMarks(position: .leading) { v in
          AxisGridLine()
          AxisValueLabel { Text(v.as(Double.self).map { Format.num($0, 0) } ?? "") }
        }
      }
      .chartOverlay { proxy in
        GeometryReader { geo in
          Rectangle().fill(.clear).contentShape(Rectangle())
            .onTapGesture { at in
              guard let frame = proxy.plotFrame else { return }
              let origin = geo[frame].origin
              let tap = CGPoint(x: at.x - origin.x, y: at.y - origin.y)
              picked = points.min { a, b in distance(proxy, a, tap) < distance(proxy, b, tap) }
                .flatMap { distance(proxy, $0, tap) < 44 ? $0 : nil }
            }
        }
      }
      .frame(height: 200)
      .padding(.top, 8)

      if let picked {
        Text(
          "Night after \(Format.dayLabel(picked.day)): " + (axis.picked(picked.x).map { "\($0), " } ?? "")
            + "\(outcomeText(outcome).label) \(outcomeValue(outcome, picked.y))" + (picked.note.map { " \($0)" } ?? "")
        )
        .font(.xs).monospacedDigit()
      }
      Text(
        "x: \(axis.axis), y: \(outcomeText(outcome).label), \(outcomeText(outcome).unit) \(line != nil ? "vs \(against(outcome))" : "vs matched nights")"
      )
      .font(.xs).foregroundStyle(.secondary)
    }
  }

  private func distance(_ proxy: ChartProxy, _ p: ChartDot, _ tap: CGPoint) -> CGFloat {
    guard let pos = proxy.position(for: (x: p.x, y: p.y)) else { return .infinity }
    return hypot(pos.x - tap.x, pos.y - tap.y)
  }
}
