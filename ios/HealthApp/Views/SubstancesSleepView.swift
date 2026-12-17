// Insights → Substances and sleep (step 7b): pick Alcohol, Nicotine, Caffeine
// or a supplement and an outcome; matched nights while there are few, then
// the Bayesian fit with its likely range, a chart (tap a dot) and the
// caffeine half-life line. The fits' details and what else differs on those
// nights are behind How it's worked out (SubstancesSleepDetails.swift). The
// analysis runs on the phone per selection. The texts and the chart:
// SubstanceSleepChart.swift.
import Charts
import HealthCore
import HealthData
import SwiftUI

private enum Choice: Hashable {
  case substance(DoseSubstance)
  case supplement(String)
}

struct SubstancesSleepCard: View {
  let dose: DoseData
  @State private var picked: Choice?
  @State private var chosenOutcome: DoseOutcome = .hrv
  /// How far back nights are compared (batch D): 90 days, 180 or a year,
  /// Insights' (`InsightsPeriod`), so Eating before bed follows.
  @Binding var periodDays: Int
  /// How it's worked out's sheet, opened by the screen's top-bar ⓘ.
  @Binding var workedOpen: Bool
  static let periods: [(value: Int, label: String)] = [(90, "90 days"), (180, "180 days"), (365, "1 year")]

  private var choices: [(choice: Choice, label: String)] {
    DoseSubstance.allCases.map { (Choice.substance($0), substanceText($0).label) }
      + dose.supplements.map { (Choice.supplement($0.key), $0.name) }
  }

  var body: some View {
    let first: Choice =
      dose.firstLog != nil || dose.supplements.isEmpty ? .substance(.alcohol) : .supplement(dose.supplements[0].key)
    let current = choices.first { $0.choice == picked }?.choice ?? first
    let supplement: SupplementInfo? =
      if case .supplement(let key) = current { dose.supplements.first { $0.key == key } } else { nil }
    let outcome = chosenOutcome

    // The period picked, the caffeine-free level from Settings; clean nights from the whole period.
    let today = FoodDay.dayKey(Date())
    let opts = DoseOptions.phone(dose.caffeineLevel)
    let all = Dose.inPeriod(dose.nights, today: today, days: periodDays)
    let substanceNights = Dose.inPeriod(dose.substanceNights, today: today, days: periodDays)
    let periodStart = FoodDay.addDays(today, 1 - periodDays)
    let sub: (r: DoseResult, c: Confounding)? =
      if case .substance(let s) = current, dose.firstLog != nil {
        (
          Dose.response(substanceNights, s, outcome, opts),
          Dose.confounding(Dose.analysedNights(substanceNights, outcome).nights, opts)
        )
      } else { nil }
    let supp: (r: SupplementResult, c: SupplementConfounding)? = supplement.map { s in
      (
        SupplementResponse.response(all, s, outcome, opts),
        SupplementResponse.confounding(
          Dose.analysedNights(SupplementResponse.nights(all, since: s.since, key: s.key).nights, outcome).nights, key: s.key, opts,
          among: Set(dose.supplements.map(\.key)))
      )
    }
    // The first night only when it's inside the period (less text, 2026-11-27).
    let since: String? =
      if let supplement, supplement.since >= periodStart {
        "since \(Format.dayLabel(supplement.since)), your first log of \(supplement.name)"
      } else if supplement == nil, let start = dose.start, start >= periodStart, let firstLog = dose.firstLog,
        let t = Timestamp.parse(firstLog)
      {
        "since \(Format.shortDate(t))"
      } else { nil }
    // No device name ("Oura") under the results (user, 2026-11-27); the first night stays.
    let startsNote = supplement == nil && dose.firstLog == nil
    // The nights after days marked not logged for substances that this analysis would have used.
    let leftOut = (supplement?.since ?? dose.start).map {
      UnknownNights.count(dose.unknownNights, today: today, days: periodDays, since: $0)
    } ?? 0

    VStack(alignment: .leading, spacing: 4) {
      if dose.firstLog == nil && dose.supplements.isEmpty {
        // No ⓘ on the card: this screen's is in its top bar (the user's pick, 2026-11-27).
        Text("Starts from your first log on the Substances tab.").font(.sm).foregroundStyle(.secondary)
      } else {
        if startsNote {
          Text("Starts from your first caffeine, nicotine, drink or night out on the Substances tab.")
            .font(.xs).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        ChoiceGrid(
          title: "Substance", options: choices.map { ($0.choice, $0.label) }, current: current, columns: 3
        ) { picked = $0 }
        .padding(.top, startsNote ? 8 : 0)

        OutcomeChips(current: outcome) { chosenOutcome = $0 }
          .padding(.top, 10)

        WebSegmented(selection: $periodDays, options: Self.periods, inCard: true)
          .padding(.top, 10)
          .accessibilityIdentifier("insights.substancesPeriod")

        if let sub {
          DoseResultView(r: sub.r)
          if sub.r.substance == .alcohol {
            AlcoholSleepBlock(r: sub.r, sexKnown: dose.sexKnown, hasWeight: dose.hasWeight)
          }
          if sub.r.substance == .caffeine {
            HalfLifeLine(fit: dose.halfLife)
          }
        }
        if let supp, let supplement {
          SupplementResultView(r: supp.r, name: supplement.name)
          if let t = supp.r.timingMin {
            Text("Last dose usually \(Format.hoursMinutes(t)) before sleep.")
              .font(.xs).foregroundStyle(.secondary).monospacedDigit().padding(.top, 2)
          }
        }
        if !startsNote, let since {
          Text(since.prefix(1).uppercased() + since.dropFirst())
            .font(.xs).foregroundStyle(.secondary).padding(.top, 8)
        }
        if !startsNote, leftOut > 0 {
          Text("\(nightsText(leftOut)) left out: substances not logged")
            .font(.xs).foregroundStyle(.secondary).monospacedDigit().padding(.top, since == nil ? 8 : 0)
        }
      }
    }
    // The fits' details and what else differs first, then the method (2026-11-27).
    .workedOutSheet(open: $workedOpen) {
      WorkedOutPoints(ids: dose.showSupplements ? ["substances-sleep", "supplements-sleep"] : ["substances-sleep"]) {
        SubstancesSleepDetails(
          sub: sub, supp: supp, supplement: supplement,
          halfLife: sub?.r.substance == .caffeine
            ? HalfLifeLine.notes(dose.halfLife, source: dose.halfLifeSource, inUseH: dose.halfLifeInUseH) : []
        ) { key in dose.supplements.first { $0.key == key }?.name ?? key }
      }
    }
  }
}

/// The Metric grid (HRV, Heart rate, …), shared with Eating before bed.
struct OutcomeChips: View {
  /// Without Readiness (Oura's mix of HRV, heart rate and sleep, so it repeats
  /// them) and the next-day steps and calories (shown elsewhere): the user's
  /// pick 2026-11-27, an even 3 × 2 for substances and supplements alike.
  static let shown: [DoseOutcome] = [.hrv, .hr, .deep, .rem, .latency, .efficiency]
  let current: DoseOutcome
  /// The card's ⓘ when this grid starts the card (Eating before bed).
  var info: Binding<Bool>?
  let pick: (DoseOutcome) -> Void

  var body: some View {
    ChoiceGrid(
      title: "Metric", options: Self.shown.map { ($0, $0 == .latency ? "Falling asleep" : outcomeText($0).label) },
      current: current, columns: 3, info: info, pick: pick)
  }
}

// MARK: Alcohol, nicotine, caffeine

private struct DoseResultView: View {
  let r: DoseResult

  var body: some View {
    let s = substanceText(r.substance)
    let o = outcomeText(r.outcome)
    let axis = substanceAxis(r.substance)
    Group {
      if r.nights == 0 {
        Text("No nights with \(o.label) against your normal yet.").font(.sm).foregroundStyle(.secondary)
      } else {
        switch r.kind {
        case .none:
          Text(
            "No nights \(s.nights) yet (\(nightsText(r.nights)) analysed, \(r.clean) without alcohol, nicotine or late caffeine)."
          )
          .font(.sm).foregroundStyle(.secondary)
        case .matched(let m):
          VStack(alignment: .leading, spacing: 2) {
            if let mean = m.meanDiff, let lo = m.minDiff, let hi = m.maxDiff {
              Headline(outcomeValue(r.outcome, mean), "\(o.label) vs matched nights")
              Text(
                "\(nightsText(m.points.count)) \(s.nights) vs \(m.matchedClean) matched night\(m.matchedClean == 1 ? "" : "s"), range \(outcomeValue(r.outcome, lo)) to \(outcomeValue(r.outcome, hi))"
                  + (m.unmatched > 0 ? ", \(m.unmatched) without a matched night" : "")
              )
              .font(.sm).foregroundStyle(.secondary).monospacedDigit()
            } else {
              Text(
                "\(nightsText(m.unmatched)) \(s.nights), none with a matched night yet (a caffeine-free night without alcohol or nicotine in this period, in bed within \(Format.num(Dose.phoneMatchBedtimeMin / 60, 0)) hours of the same time)."
              )
              .font(.sm).foregroundStyle(.secondary)
            }
            if !m.points.isEmpty {
              DoseChart(
                outcome: r.outcome, axis: axis,
                points: m.points.map { ChartDot(day: $0.day, x: $0.x, y: $0.y, note: "vs \(nightsText($0.matches ?? 0))") },
                line: nil)
            }
          }
        case .regression(let f, _):
          DoseFitBlock(outcome: r.outcome, fit: f, per: s.per, axis: axis)
        }
      }
    }
    .padding(.top, 10)
  }
}

struct Headline: View {
  let big: String
  let small: String
  init(_ big: String, _ small: String) {
    self.big = big
    self.small = small
  }
  var body: some View {
    (Text(big).font(.xl2.bold()) + Text("  \(small)").font(.sm.weight(.medium)).foregroundStyle(.secondary))
      .monospacedDigit()
  }
}

// MARK: Supplements

private struct SupplementResultView: View {
  let r: SupplementResult
  let name: String

  var body: some View {
    let o = outcomeText(r.outcome)
    Group {
      if r.nights == 0 {
        Text("No nights with \(o.label) against \(against(r.outcome)) yet since your first log of \(name).")
          .font(.sm).foregroundStyle(.secondary)
      } else {
        switch r.kind {
        case .none:
          Text("No nights with \(name) yet (\(nightsText(r.nights)) analysed).").font(.sm).foregroundStyle(.secondary)
        case .matched(let m):
          VStack(alignment: .leading, spacing: 2) {
            if let mean = m.meanDiff, let lo = m.minDiff, let hi = m.maxDiff {
              Headline(outcomeValue(r.outcome, mean), "\(o.label) vs matched nights")
              Text(
                "\(nightsText(m.points.count)) with \(name) vs \(m.matchedClean) matched night\(m.matchedClean == 1 ? "" : "s") without, range \(outcomeValue(r.outcome, lo)) to \(outcomeValue(r.outcome, hi))"
                  + (m.unmatched > 0 ? ", \(m.unmatched) without a matched night" : "")
              )
              .font(.sm).foregroundStyle(.secondary).monospacedDigit()
            } else if r.clean == 0 {
              Text("\(nightsText(r.exposed)) with \(name), none without it to compare with yet.")
                .font(.sm).foregroundStyle(.secondary)
            } else {
              Text(
                "\(nightsText(m.unmatched)) with \(name), none with a matched night yet (a night without it in this period, in bed within \(Format.num(Dose.phoneMatchBedtimeMin / 60, 0)) hours of the same time)."
              )
              .font(.sm).foregroundStyle(.secondary)
            }
            if !m.points.isEmpty {
              DoseChart(
                outcome: r.outcome, axis: dateAxis,
                points: m.points.map {
                  ChartDot(
                    day: $0.day, x: (parseMs("\($0.day)T00:00:00Z") ?? 0) / Stats.dayMs, y: $0.y,
                    note: "vs \(nightsText($0.matches ?? 0)) without")
                }, line: nil)
            }
          }
        case .regression(let f):
          VStack(alignment: .leading, spacing: 2) {
            Text(outcomeValue(r.outcome, f.effect.estimate)).font(.xl2.bold()).monospacedDigit()
            Text("\(o.label), nights with \(name) vs without").font(.sm.weight(.medium)).foregroundStyle(.secondary)
            // The 95 %, the adjustments and n behind How it's worked out (2026-11-27).
            Text("Likely \(outcomeValue(r.outcome, f.effect.low)) to \(outcomeValue(r.outcome, f.effect.high))")
              .font(.sm).foregroundStyle(.secondary).monospacedDigit()
            DataShareLine(share: f.dataShare)
            // Spread the dots a little sideways so nights with the same value don't hide each other.
            DoseChart(
              outcome: r.outcome, axis: takenAxis(name),
              points: f.points.enumerated().map { i, p in
                let spread = ((Double(i) * 0.618).truncatingRemainder(dividingBy: 1) - 0.5) * 0.3
                return ChartDot(day: p.day, x: p.x + spread, y: p.y, note: nil)
              }, line: f.line)
          }
        }
      }
    }
    .padding(.top, 10)
  }
}

// What else differs (12c): SubstancesSleepDetails.swift.

/// How much of a Bayesian answer is your nights: it starts at "no effect"
/// and your nights pull it. Shown only below 90 %, when it changes how to
/// read the answer (less text, 2026-11-27).
struct DataShareLine: View {
  let share: Double
  var body: some View {
    let pct = Int(jsRound(share * 100))
    if pct < 90 {
      Text(
        pct >= 50
          ? "Mostly from your nights (\(pct) %); more nights narrow it."
          : "Still mostly the cautious starting point (\"no effect\"); your nights: \(pct) %."
      )
      .font(.xs)
      .foregroundStyle(.primary.opacity(0.7))
      .monospacedDigit()
      .padding(.top, 2)
    }
  }
}

/// Your caffeine half-life from your nights, or how far it is from being
/// worked out; its nights and which half-life the app uses are behind How
/// it's worked out (`notes`, 2026-11-27).
private struct HalfLifeLine: View {
  let fit: HalfLifeFit
  var body: some View {
    Group {
      switch fit {
      case .fitted(let h, let low, let high, _):
        Text("Your nights fit a caffeine half-life of about ") + Text("\(Format.kg(h)) h").bold().foregroundStyle(.primary)
          + Text(" (likely \(Format.kg(low))–\(Format.kg(high)) h).")
      case .notYet(let nights, let needed, _, let timing):
        Text(
          timing
            ? "Your nights can't estimate your caffeine half-life yet: your caffeine comes at about the same time each day, so they can't tell 4 h from 6 h."
            : "Your nights estimate your caffeine half-life from \(needed) nights with caffeine; \(nights) so far.")
      }
    }
    .font(.sm)
    .foregroundStyle(.primary.opacity(0.7))
    .monospacedDigit()
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .chipBackground(radius: 12)
    .padding(.top, 8)
  }
}

extension HalfLifeLine {
  /// The fit's nights and which half-life the app counts caffeine left with
  /// (Settings → Substances → Caffeine half-life, and the hours it gives).
  static func notes(_ fit: HalfLifeFit, source: HalfLifeSource, inUseH: Double) -> [String] {
    var out: [String] = []
    if case .fitted(_, _, _, let nights) = fit { out.append("Caffeine half-life: from \(nights) nights with caffeine.") }
    let fitted = if case .fitted = fit { true } else { false }
    switch source {
    case .nights:
      out.append(
        fitted
          ? "The app uses it for the caffeine left at sleep onset and \"mostly cleared\"."
          : "Until then the app uses 4 h, the average.")
    case .average: out.append("The app uses 4 h, the average (Settings → Substances).")
    case .own: out.append("The app uses your own \(Format.kg(inUseH)) h (Settings → Substances).")
    }
    return out
  }
}

// MARK: Chart axes

private func substanceAxis(_ s: DoseSubstance) -> AxisSpec {
  AxisSpec(
    axis: substanceText(s).axis,
    tick: { v in Format.num(v, s == .alcohol && v.truncatingRemainder(dividingBy: 1) != 0 ? 1 : 0) },
    picked: { substanceText(s).dose($0) }, domain: nil, fromZero: true, ticks: nil)
}

private let dateAxis = AxisSpec(
  axis: "night", tick: { Format.dayMonth(isoString(ms: jsRound($0) * Stats.dayMs).prefix(10).description) },
  picked: { _ in nil }, domain: nil, fromZero: false, ticks: nil)

private func takenAxis(_ name: String) -> AxisSpec {
  AxisSpec(
    axis: "without or with \(name)", tick: { $0 == 0 ? "without" : $0 == 1 ? "with" : "" },
    picked: { "\($0 >= 0.5 ? "with" : "without") \(name)" }, domain: -0.5...1.5, fromZero: false, ticks: [0, 1])
}
