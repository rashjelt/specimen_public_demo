// One night's summary (step 5c): what you
// had (alcohol, nicotine, caffeine and the supplements and medicines with
// Affects sleep on), how you slept against your own normal, the day after
// and the next gym session, the logged list and Delete night out. Its
// numbers are grouped value rows (`ValueRows`). Neutral numbers, no scores;
// BAC only here, rough and for comparing your own nights.
import HealthCore
import HealthData
import SwiftUI

struct NightSummaryView: View {
  let session: UserSession
  let day: String
  @State private var screen: NightScreen?
  /// The night's readout stopped before its first value (answer 10a).
  @State private var unreadable = false
  @State private var confirmDelete = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollViewReader { proxy in
      CardList {
        if let screen {
          if let s = screen.summary {
            content(s, screen)
          } else {
            Text("No sleep or night out recorded for this night.").foregroundStyle(.secondary)
          }
        } else if unreadable {
          Section { UnreadableLine() }
        }
      }
      .navigationTitle("Night of \(Format.dayLabel(day))")
      .navigationBarTitleDisplayMode(.inline)
      .task {
        if await ReadoutFeed.run(session.readouts.night(day), name: "night", hadValue: screen != nil, receive: { screen = $0 }) {
          unreadable = true
        }
      }
      #if DEBUG
        // Read-only Simulator checks see the lower half without a swipe
        // (SIMCTL_CHILD_SPECIMEN_SCROLL=bottom), once the first value is drawn.
        .task(id: screen != nil) {
          guard screen != nil, ProcessInfo.processInfo.environment["SPECIMEN_SCROLL"] == "bottom" else { return }
          try? await Task.sleep(for: .milliseconds(500))
          proxy.scrollTo("how", anchor: .bottom)
        }
      #endif
    }
  }

  @ViewBuilder private func content(_ s: NightSummary, _ screen: NightScreen) -> some View {
    let unit = s.unit
    Section(heading: "What you had") {
      let i = s.inputs
      // A day marked not logged for substances: whatever was logged still lists.
      if s.substancesNotLogged {
        Text("Substances weren't logged this day.").font(.sm).foregroundStyle(.secondary)
      } else if i.alcohol == nil && i.nicotine == nil && i.caffeine == nil {
        Text("No alcohol, nicotine or caffeine logged.").font(.sm).foregroundStyle(.secondary)
      }
      valueRows(hadGroups(s, items: screen.items, sexKnown: screen.sexKnown))
    }
    sleep(s)
    if let next = s.nextDay {
      Section(heading: "Next day: \(Format.dayLabel(next.day))") {
        let day =
          next.complete
          ? [vs("Steps", next.steps, unit: "", usual: true), vs("Food (drinks left out)", next.food, unit: "kcal", usual: true)]
            .compactMap { $0 } : []
        if !next.complete {
          Text("Shown once the day is over.").font(.sm).foregroundStyle(.secondary)
        } else if day.isEmpty {
          Text("No steps or food logged to compare.").font(.sm).foregroundStyle(.secondary)
        }
        let gym = s.session.map { g in
          ValueRow(
            label: "Next gym session", value: "e1RM \(Format.pct(g.medianPct))",
            note: "vs your \(Format.num(NightOutcomes.trendDays / 7, 0))-week trend (\(g.exercises) exercises), \(Timestamp.parse(g.at).map { Format.shortDate($0) } ?? g.at)")
        }
        valueRows([day, gym.map { [$0] } ?? []])
      }
    }
    if !screen.rows.isEmpty {
      Section(heading: "Logged") {
        ForEach(screen.rows) { r in
          VStack(alignment: .leading, spacing: 2) {
            Text(r.name).fontWeight(.medium).lineLimit(1)
            Text("\(clock(r.at))\(r.detail.isEmpty ? "" : ", \(r.detail)")")
              .font(.sm).foregroundStyle(.secondary).monospacedDigit()
          }
        }
      }
    }
    if let area = HowText.areas.first(where: { $0.id == "substances" }) {
      Section {
        NavigationLink {
          HowAreaView(area: area, openTopic: "night-summary")
        } label: {
          Text("How these are worked out").font(.sm).foregroundStyle(.secondary)
        }
        .id("how")
      }
    }
    if !unit.nightsOut.isEmpty {
      Section {
        Button("Delete night out", role: .destructive) { confirmDelete = true }
          .frame(maxWidth: .infinity)
          .fontWeight(.semibold)
          .confirmationDialog("Delete this night out? Past logs stay saved.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete night out", role: .destructive) { delete(unit.nightsOut.map(\.row.id)) }
          }
        if let error { Text(error).font(.sm).foregroundStyle(.red) }
      }
    }
  }

  // MARK: What you had

  /// A card's grouped value rows (DESIGN.md "Grouped value rows"), empty groups left out.
  @ViewBuilder private func valueRows(_ groups: [[ValueRow]]) -> some View {
    let shown = groups.filter { !$0.isEmpty }
    if !shown.isEmpty { ValueRows(groups: shown).rowPadding(16) }
  }

  /// A group each for alcohol, nicotine, caffeine and the supplements and
  /// medicines that affect sleep (`NightScreen.items`).
  private func hadGroups(_ s: NightSummary, items: [TakenSupplement], sexKnown: Bool) -> [[ValueRow]] {
    let i = s.inputs
    let out = s.unit.nightsOut.first
    // Alcohol's rows in order: how much, when, the estimates.
    var amount: [ValueRow] = []
    var timing: [ValueRow] = []
    var estimates: [ValueRow] = []
    if let a = i.alcohol {
      amount = [
        ValueRow(
          label: "Alcohol", value: Format.drinksText(a.drinks),
          note: "\(Format.num(a.grams, 0)) g, \(Format.num(a.standardDrinks, 1)) standard drinks"),
        ValueRow(label: "Average strength", value: "\(Format.num(a.avgAbv, 1)) % vol"),
        ValueRow(label: "Spirits (over \(Format.num(NightSummaries.spiritsAbv, 0)) %)", value: "\(Format.metric(a.spiritsShare * 100)) % of the alcohol"),
      ]
      timing = [
        ValueRow(
          label: "Start → last drink", value: "\(clock(a.start)) → \(clock(a.lastAt))", note: Format.hoursMinutes(a.durationMin)),
        ValueRow(label: "Pace", value: "\(Format.num(a.paceGPerHour, 0)) g an hour"),
      ]
      if let m = a.lastToSleepMin { timing.append(ValueRow(label: "Last drink → sleep", value: Format.hoursMinutes(m))) }
      if s.unit.onset != nil {
        // The note once, under the group's last row: it holds for both estimates.
        let rough = "rough, for comparing your own nights"
        let duringSleep = alcoholSleepValue(a, sexKnown: sexKnown)
        estimates.append(
          ValueRow(
            label: "Est. BAC at sleep onset",
            value: a.bac.map { "\(Format.num($0, 2)) ‰" } ?? (sexKnown ? "needs a weight" : "needs biological sex assigned at birth"),
            note: duringSleep == nil ? rough : nil))
        if let v = duringSleep { estimates.append(ValueRow(label: "Est. alcohol during sleep", value: v, note: rough)) }
      }
    }
    var nicotine: [ValueRow] = []
    if let n = i.nicotine {
      nicotine.append(
        ValueRow(
          label: "Nicotine", value: "\(Format.unitCounts(n.byUnit))\(n.mg.map { ", \(Intake.mgText($0)) mg" } ?? "")",
          note: "last \(clock(n.lastAt))"))
      if let m = n.lastToSleepMin { nicotine.append(ValueRow(label: "Last nicotine → sleep", value: Format.hoursMinutes(m))) }
    }
    var caffeine: [ValueRow] = []
    if let c = i.caffeine {
      caffeine.append(
        ValueRow(label: out != nil ? "Caffeine total, day and night" : "Caffeine total that day", value: "\(Format.metric(c.mg)) mg"))
      if let left = c.leftAtOnsetMg {
        caffeine.append(
          ValueRow(label: "Caffeine at sleep onset", value: "~\(Format.metric(left)) mg", note: "est. left in the body, half-life \(Format.kg(c.halfLifeH)) h"))
      }
      if let b = c.bigDose {
        caffeine.append(
          ValueRow(
            label: "Late", value: "\(Format.metric(b.mg)) mg \(Format.hoursMinutes(b.hoursBefore * 60)) before sleep", note: "a big dose"))
      }
    }
    // A dose taken during the night out says so in its note (the groups have no headings).
    let start = out.flatMap { parseMs($0.row.startedAt) }
    let taken = items.map { t in
      let during = start.map { (parseMs(t.lastAt) ?? 0) >= $0 } ?? false
      let when =
        t.lastToSleepMin.map { "\(t.doses > 1 ? "last dose " : "")\(Format.hoursMinutes($0)) before sleep" }
        ?? "last \(clock(t.lastAt))"
      return ValueRow(
        label: t.name, value: Format.doseText(dose: t.doses, strength: t.strength?.amount, strengthUnit: t.strength?.unit),
        note: "\(during ? "during the night out, " : "")\(when)")
    }
    return [amount, timing, estimates, nicotine, caffeine, taken]
  }

  // MARK: Sleep

  @ViewBuilder private func sleep(_ s: NightSummary) -> some View {
    let unit = s.unit
    let slept = !unit.noSleep && unit.sleep != nil
    let o = s.outcomes.flatMap { slept && $0.baselineNights >= NightOutcomes.minBaseline ? $0 : nil }
    // Shown with or without a normal to compare against.
    let asleep = slept ? unit.onset.map { [ValueRow(label: "Fell asleep at", value: Format.clock(dateFromMs($0)))] } ?? [] : []
    Section {
      if unit.noSleep {
        Text("No sleep recorded: this night stays out of the sleep and HRV comparisons.").font(.sm)
          .foregroundStyle(.secondary)
      } else if unit.sleep == nil {
        Text(longAgo(unit) ? "No sleep data for this night." : "Waiting for Oura's sleep.").font(.sm)
          .foregroundStyle(.secondary)
      } else if let o {
        // The heart's numbers, the sleep's, then readiness and the way back.
        valueRows([
          asleep,
          [
            vs(
              "HRV", o.hrv, unit: "ms",
              diff: { v in "\(Format.pct(v.diff))\(v.sds.map { " (\(Format.signed($0, 1)) SD)" } ?? "")" }),
            vs(o.source == .oura ? "Lowest heart rate" : "Resting heart rate", o.lowestHr, unit: "bpm"),
            vs("Average heart rate", o.avgHr, unit: "bpm"),
          ].compactMap { $0 },
          [
            vs("Time to fall asleep", o.latencyMin, unit: "min"),
            vs("Efficiency", o.efficiency, unit: "%"),
            vs("Deep sleep", o.deepMin, unit: "min", extra: o.deepPct),
            vs("REM sleep", o.remMin, unit: "min", extra: o.remPct),
          ].compactMap { $0 },
          [
            vs("Readiness", o.readiness, unit: ""),
            o.recovery.map(recoveryRow),
          ].compactMap { $0 },
        ])
      } else {
        valueRows([asleep])
        Text(
          "Needs \(NightOutcomes.minBaseline) nights without alcohol, nicotine or other substance that affects sleep in the \(NightOutcomes.baselineDays) days before (\(s.outcomes?.baselineNights ?? 0) so far)."
        )
        .font(.sm).foregroundStyle(.secondary)
      }
    } header: {
      CardHeader { Text("Sleep vs your normal") }
    } footer: {
      if let o {
        CardFooter {
          Text("Normal = your last \(o.baselineNights) nights without alcohol, nicotine or other substance that affects sleep, \(o.source.label).")
        }
      }
    }
  }

  /// A number against your normal: the normal under the label, the
  /// difference under the value, no colour.
  private func vs(
    _ label: String, _ v: VsNormal?, unit: String, extra: VsNormal? = nil, usual: Bool = false, diff: ((VsNormal) -> String)? = nil
  ) -> ValueRow? {
    guard let v else { return nil }
    let u = unit.isEmpty ? "" : " \(unit)"
    let value = "\(Format.metric(v.value))\(u)\(extra.map { " (\(Format.metric($0.value)) %)" } ?? "")"
    let d = diff?(v) ?? "\(Format.signed(v.diff, 0))\(u)"
    return ValueRow(
      label: label, value: value, note: d,
      labelNote: "\(usual ? "usual" : "normal") \(Format.metric(v.normal))\(u)\(extra.map { " (\(Format.metric($0.normal)) %)" } ?? "")")
  }

  private func longAgo(_ unit: SleepUnit) -> Bool {
    guard let end = unit.nightsOut.last?.end.flatMap({ parseMs($0.at) }) else { return false }
    return epochMs(Date()) - end > 36 * Stats.hourMs
  }

  /// The short answer as the value, the rest as its note: a long value
  /// squeezed the long label.
  private func recoveryRow(_ r: Recovery) -> ValueRow {
    let label = "HRV back in your normal range"
    func nights(_ n: Int) -> String { "\(n) night\(n == 1 ? "" : "s")" }
    return switch r {
    case .within: ValueRow(label: label, value: "it stayed in range")
    case .back(let n): ValueRow(label: label, value: "after \(nights(n))")
    case .interrupted(let n):
      ValueRow(
        label: label, value: "not known",
        note:
          "Count stopped after \(nights(n)): a night that doesn't count toward your normal came first (something that affects sleep, or a day marked not logged).")
    case .notYet(let n): ValueRow(label: label, value: "not back yet", note: n > 0 ? "\(nights(n)) so far" : nil)
    case .notBack(let n): ValueRow(label: label, value: "not back after \(n) nights")
    }
  }

  private func clock(_ iso: String) -> String { Timestamp.parse(iso).map(Format.clock) ?? "" }

  private func delete(_ ids: [String]) {
    error = nil
    do {
      // All or none: a failure keeps every night.
      try session.write { try $0.deleteNights(ids: ids) }
      dismiss()
    } catch {
      self.error = "Couldn't delete the night — try again."
    }
  }
}

