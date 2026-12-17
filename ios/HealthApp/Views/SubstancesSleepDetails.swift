// Insights → Substances and sleep: what sits behind How it's worked out
// (less text, 2026-11-27): the fits' details and what else differs on
// those nights (12c). Moved out of SubstancesSleepView.swift with them.
import HealthCore
import HealthData
import SwiftUI

/// The details above How it's worked out's explanations: one point per
/// fit, then what else differs.
struct SubstancesSleepDetails: View {
  let sub: (r: DoseResult, c: Confounding)?
  let supp: (r: SupplementResult, c: SupplementConfounding)?
  let supplement: SupplementInfo?
  let halfLife: [String]
  let nameOf: (String) -> String

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      // Not empty: its slot alone left a 12 pt gap at the sheet's top.
      if !notes.isEmpty { HowPoints(items: notes) }
      if let sub, sub.r.nights > 0 { ConfoundingBlock(c: sub.c, substance: sub.r.substance) }
      if let supp, let supplement, supp.r.exposed > 0 {
        SupplementConfoundingBlock(c: supp.c, name: supplement.name, nameOf: nameOf)
      }
    }
  }

  /// Only what the How text under it doesn't say: its first point is each
  /// night against your normal, and "Likely" as the 95 % range.
  private var notes: [String] {
    let fits = sub.map { doseNotes($0.r) } ?? []
    let suppFits = supp.flatMap { s in supplement.map { supplementNotes(s.r, name: $0.name) } } ?? []
    return fits + halfLife + suppFits
  }

  /// "Per standard drink: adjusted for bedtime, …; n = 30 nights, 8 with alcohol."
  private func doseNotes(_ r: DoseResult) -> [String] {
    guard r.nights > 0, case .regression(let f, let notAdjusted) = r.kind else { return [] }
    let s = substanceText(r.substance)
    var out = [
      "\(s.per.prefix(1).uppercased())\(s.per.dropFirst()): adjusted for \(listText(adjustedLabels(f.adjustedFor))); n = \(f.n) nights, \(r.exposed) \(s.nights)"
        + (notAdjusted.isEmpty ? "" : ". No nights with \(listText(notAdjusted.map(\.rawValue))), so not in the model") + "."
    ]
    if let load = r.load {
      out.append(
        "Per ‰ × hour of alcohol during sleep (1 ‰ for an hour, or 0.5 ‰ for two): adjusted for \(listText(adjustedLabels(load.fit.adjustedFor, inLoad: true))); n = \(load.fit.n) nights, \(r.exposed) with alcohol."
      )
    }
    return out
  }

  private func supplementNotes(_ r: SupplementResult, name: String) -> [String] {
    var out: [String] = []
    if r.nights > 0, case .regression(let f) = r.kind {
      out.append(
        "\(name): "
          + (f.adjustedFor.isEmpty
            ? "" : "adjusted for \(listText(f.adjustedFor.map { $0 == "caffeine" ? "caffeine left" : "bedtime" })); ")
          + "n = \(f.n) nights, \(r.exposed) with \(name).")
    }
    if r.timingMin != nil { out.append("Last dose before sleep: the median of the nights with it.") }
    if r.leftOut > 0 {
      out.append("\(nightsText(r.leftOut)) with a night out, alcohol, nicotine or other substance that affects sleep left out.")
    }
    return out
  }
}

// MARK: What else differs (12c)

private func comboLabel(_ a: Bool, _ n: Bool, _ c: Bool) -> String {
  let parts = [a ? "alcohol" : nil, n ? "nicotine" : nil, c ? "late caffeine" : nil].compactMap { $0 }
  if parts.isEmpty { return "None" }
  if parts.count == 3 { return "All three" }
  let text = parts.joined(separator: " + ")
  return text.prefix(1).uppercased() + text.dropFirst() + (parts.count == 1 ? " only" : "")
}

/// The blocks' title, as WorkedOutPoints' explanation titles. `Color.primary`:
/// `.primary` resolves against the block's secondary style and stays grey.
private struct WhatElseDiffers: View {
  var body: some View { Text("What else differs").font(.sm.weight(.medium)).foregroundStyle(Color.primary) }
}

private struct ConfoundingBlock: View {
  let c: Confounding
  let substance: DoseSubstance
  @Environment(\.pointsStyle) private var pointsStyle

  var body: some View {
    let r = { (x: Confounding.Correlation) in x.r.map { "r \(Format.signed($0, 2))" } ?? "too few nights" }
    let ab = c.correlations[0]
    let length = Array(c.correlations.dropFirst())
    let lines = c.without.filter { $0.with == substance || $0.without == substance }
    VStack(alignment: .leading, spacing: 8) {
      // That these come together and can't show a cause is the How text's last point.
      WhatElseDiffers()
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
        ForEach(0..<4, id: \.self) { row in
          GridRow {
            ForEach(0..<2, id: \.self) { col in
              let k = c.combos[row * 2 + col]
              HStack {
                Text(comboLabel(k.alcohol, k.nicotine, k.caffeine))
                Spacer()
                Text("\(k.nights)").foregroundStyle(Color.primary)
              }
            }
          }
        }
      }
      .font(.xs)
      .monospacedDigit()
      Text(
        "Alcohol and bedtime: \(r(ab)) (\(nightsText(ab.n))). On nights with alcohol, alcohol and night length: \(r(length[0])); bedtime and night length: \(r(length[1])) (\(nightsText(length[0].n)))."
      )
      .font(.xs).monospacedDigit()
      if !lines.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          ForEach(Array(lines.enumerated()), id: \.offset) { _, w in
            Text(
              "\(substanceText(w.with).name) without \(substanceText(w.without).name.lowercased()): \(nightsText(w.nights))"
                + (w.tooFew ? ", too few to separate the two" : ""))
          }
        }
        .font(.xs).monospacedDigit()
      }
      if substance == .alcohol, let left = c.sleepLeft {
        SleepLeftLine(left: left).font(.xs).monospacedDigit()
      }
    }
    .font(.sm)
    .foregroundStyle(pointsStyle)
  }
}

private struct SupplementConfoundingBlock: View {
  let c: SupplementConfounding
  let name: String
  let nameOf: (String) -> String
  @Environment(\.pointsStyle) private var pointsStyle

  var body: some View {
    let bed = { (m: Double?) in m.map(Format.minutesClock) ?? "—" }
    VStack(alignment: .leading, spacing: 8) {
      // Why you took it and that it can't show a cause: Supplements and sleep's How text.
      WhatElseDiffers()
      VStack(alignment: .leading, spacing: 2) {
        Text(
          "Late caffeine (\(Format.num(c.lateCaffeineMg)) mg or more left at sleep onset, or a big dose): \(c.lateCaffeineWith) of \(nightsText(c.withN)) with \(name), \(c.lateCaffeineWithout) of \(nightsText(c.withoutN)) without"
        )
        Text("Bedtime (median): \(bed(c.bedtimeWith)) with \(name), \(bed(c.bedtimeWithout)) without")
        ForEach(c.together, id: \.key) { t in
          Text(
            "\(name) with \(nameOf(t.key)): \(nightsText(t.nights)), \(name) without \(nameOf(t.key)): \(nightsText(t.without))"
              + (t.tooFew ? ", too few to separate the two" : ""))
        }
      }
      .font(.xs)
      .monospacedDigit()
    }
    .font(.sm)
    .foregroundStyle(pointsStyle)
  }
}
