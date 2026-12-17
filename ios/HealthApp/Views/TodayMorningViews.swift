// Today's step 6b cards:
// the AM or PM supplements still to take (tap to take one now, swipe to skip
// today), the morning after a night out (when it ended: OK, Change time,
// Didn't sleep), the night's drinks with a link to its summary, and last
// week's review on Mondays.
import HealthCore
import HealthData
import SwiftUI

/// Today's AM list until its time, the PM list from its time until the food
/// day ends (or one Daily list all day): only what's still due. A ticked
/// item keeps its check for a moment, then leaves; the card goes once
/// everything is taken.
struct Clocked<V: Sendable>: Sendable {
  let value: V
  let now: Date
}

private actor Latest<V: Sendable> {
  private var value: V?
  func set(_ v: V) -> Clocked<V> {
    value = v
    return Clocked(value: v, now: Date())
  }
  func tick() -> Clocked<V>? { value.map { Clocked(value: $0, now: Date()) } }
}

struct TodaySupplements: View {
  let home: SubstancesHome
  /// Today's clock (the list switches at its times and at 04:00), from
  /// `clocked()` through the `Observed` (a parent's @State doesn't reach into
  /// an Observed closure; a TimelineView would turn the Section into a row).
  let now: Date
  let amUntil: Double?
  let pmFrom: Double?
  /// A change to the phone's database, off the main thread; false when it
  /// failed (Today shows why).
  let write: TapWrite
  @State private var lingering: Set<String> = []
  /// Ticked rows fading out before they go (`SupplementSections.leave`).
  @State private var fading: Set<String> = []
  /// Ticks shown before the database's readout comes back (`SupplementSections.tick`).
  @State private var pending: [String: Bool] = [:]
  @Environment(\.dayMarks) private var marks

  /// The readout's values, each with the time now, and the time again
  /// every 30 s with the last value.
  static func clocked<V: Sendable>(_ values: Readouts.Values<V>) -> Readouts.Values<Clocked<V>> {
    AsyncThrowingStream { c in
      let latest = Latest<V>()
      let reader = Task {
        do {
          for try await v in values { c.yield(await latest.set(v)) }
          c.finish()
        } catch {
          c.finish(throwing: error)
        }
      }
      let ticker = Task {
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(30))
          if let x = await latest.tick() { c.yield(x) }
        }
      }
      c.onTermination = { _ in
        reader.cancel()
        ticker.cancel()
      }
    }
  }

  var body: some View {
    Group { card }
      .onChange(of: home) { _, new in SupplementSections.settle(&pending, new, now: now) }
      .onAppear { Haptic.prepare() }
  }

  @ViewBuilder private var card: some View {
    let daily = home.settings.dailyList
    let today = home.today(now: now)
    let routine = daily ? "am" : Routine.now(epochMs(now), foodDay: today, amUntil: amUntil, pmFrom: pmFrom)
    // Settings → Substances → Show Supplements.
    if home.settings.supplements, let routine {
      let supps = home.supplements
      let list = Routine.listOf(home.lists, routine).filter { i in supps.contains { $0.ref.same(i.ref) } }
      let ticks = Routine.ticks(home.lists, home.routineLogs(now: now), day: today)
      let t = Routine.listToday(list, ticks: ticks, skips: home.routine.skips, schedules: home.routine.schedules, day: today)
      let shown = list.filter { i in t.open.contains(i) || (ticks[i.id] != nil && lingering.contains(i.id)) }
      // Every row left is a ticked one fading: the whole card fades with it
      // (your choice, 2026-11-12), then goes.
      let closing = shown.allSatisfy { i in fading.contains(i.id) && (pending[i.id] ?? (ticks[i.id] != nil)) }
      if !shown.isEmpty {
        Section {
          ForEach(shown) { item in
            if let s = supps.first(where: { $0.ref.same(item.ref) }) {
              let tick = ticks[item.id]
              let on = pending[item.id] ?? (tick != nil)
              Button {
                marks.ask(day: tick == nil ? today : nil, .of(s)) {
                  SupplementSections.tick(item.id, now: on, pending: $pending) {
                    if let tick { return await SupplementSections.untick(tick, write: write) }
                    let list = Routine.logRoutine(routine, daily: daily)
                    guard await SupplementSections.log(s, routine: list, home: home, write: write) else { return false }
                    SupplementSections.leave(item.id, lingering: $lingering, fading: $fading)
                    return true
                  }
                }
              } label: {
                HStack(spacing: 12) {
                  CheckCircle(on: on)
                  // No time once ticked (2026-11-12): the row is leaving, and the
                  // time is on Substances and in the history.
                  Text(s.name).fontWeight(.medium).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(on ? .isSelected : [])
              .swipeButtons(
                tick == nil
                  ? [SwipeButton("Skip today", tint: .orange) {
                    let ref = item.ref
                    Task { _ = await write { try $0.skipRoutine(ref, routine: routine, day: today) } }
                  }] : [],
                fullSwipe: true, py: 10
              )
              .opacity(on && fading.contains(item.id) ? 0 : 1)
              .listRowBackground(Theme.surface.opacity(closing ? 0 : 1))
            }
          }
        } header: {
          // The Substances tab's AM/PM title style (batch D, 6a).
          SectionTitle(title: "\(Routine.label(routine, daily: daily)) supplements") { EmptyView() }
            .opacity(closing ? 0 : 1)
        }
      }
    }
  }
}

/// The morning after a night out: one line, one tap in the normal case.
/// With a sleep: "Night Out Ended 01:10 (fell asleep)", OK, Change time,
/// Didn't sleep. Without one, or after Didn't sleep: when did it end (the
/// last log + 1 h offered); that night stays out of the sleep and HRV
/// outcomes. Ignore it and the automatic end stays.
struct NightEndLine: View {
  enum Mode { case ask, time, noSleep }
  let night: NightEndInfo
  let send: (_ action: String, _ endAt: String?) -> Void
  @State private var mode: Mode
  @State private var picked: Date

  init(night: NightEndInfo, send: @escaping (_ action: String, _ endAt: String?) -> Void) {
    self.night = night
    self.send = send
    let noSleep = night.source != "sleep" && night.noSleepFound
    _mode = State(initialValue: noSleep ? .noSleep : .ask)
    _picked = State(initialValue: noSleep ? Self.noSleepDefault(night) : Timestamp.parse(night.endAt) ?? Date())
  }

  static func noSleepDefault(_ n: NightEndInfo) -> Date {
    dateFromMs((parseMs(n.lastLogAt) ?? 0) + NightsOut.noSleepDefaultMin * 60_000)
  }

  var body: some View {
    let sleep = night.source == "sleep"
    switch mode {
    case .time, .noSleep:
      // The clock time picked, on the most recent day it has passed.
      let at = NightsOut.instantAtClock(Format.clock(picked), now: epochMs(Date()))
      let ok = at.map { $0 >= (parseMs(night.startedAt) ?? 0) } ?? false
      VStack(alignment: .leading, spacing: 8) {
        Text(mode == .noSleep ? "No sleep recorded. When did the night out end?" : "When did the night out end?")
          .font(.sm.weight(.medium))
        HStack {
          DatePicker("End", selection: $picked, displayedComponents: .hourAndMinute).labelsHidden()
            .environment(\.timeZone, FoodDay.timeZone)
          Spacer()
          Button("OK") {
            if let at { send(mode == .noSleep ? "no_sleep" : "time", isoString(ms: at)) }
          }
          .buttonStyle(.chipAccent)
          .disabled(!ok)
          if sleep { Button("Cancel") { withAnimation(Motion.change) { mode = .ask } }.buttonStyle(.chip) }
        }
      }
    case .ask:
      let end = Timestamp.parse(night.endAt).map { Format.clock($0) } ?? ""
      // No bracketed reason for how it ended (the user's 3b, 2026-12-15).
      let why = sleep ? " (fell asleep)" : ", waiting for Oura's sleep"
      VStack(alignment: .leading, spacing: 8) {
        (Text("Night Out Ended \(end)") + Text(why).foregroundStyle(.secondary)).font(.sm).monospacedDigit()
        HStack(spacing: 8) {
          if sleep { Button("OK") { send("ok", nil) }.buttonStyle(.chipAccent) }
          Button("Change time") {
            picked = Timestamp.parse(night.endAt) ?? Date()
            // The time picker is taller than the chips: the card grows on
            // the List's own animation (DESIGN.md, Motion).
            withAnimation(Motion.change) { mode = .time }
          }
          .buttonStyle(.chip)
          Button("Didn't sleep") {
            picked = Self.noSleepDefault(night)
            withAnimation(Motion.change) { mode = .noSleep }
          }
          .buttonStyle(.chip)
        }
        .font(.sm.weight(.semibold))
      }
    }
  }
}

/// The morning after a night out or a marked night, a card of its own 8 pt
/// under Last night (the size of Food's Suggest a meal): it opens the
/// night's summary, and its value says how many drinks and how long before
/// sleep the last one was, and in one line what else was late.
struct NightNumbers: View {
  let session: UserSession
  let summary: NightSummary

  var body: some View {
    // One line, no names: they are on the summary (late doses plan, rule 4).
    let lines = [
      summary.inputs.alcohol.map { a in
        "\(Format.drinksText(a.drinks))\(a.lastToSleepMin.map { ", last one \(Format.halfHours($0)) before sleep" } ?? "")"
      },
      // Nil on a day marked not logged for substances: this line instead.
      summary.substancesNotLogged ? "Substances weren't logged this day." : NightReasons.line(summary),
    ].compactMap { $0 }
    // A row that opens a screen, what it found as its value (DESIGN.md "A
    // row that opens a new screen").
    InsightLink(
      title: NightReasons.linkLabel(hadNightOut: !summary.unit.nightsOut.isEmpty),
      value: lines.isEmpty ? nil : lines.joined(separator: "\n"), ownCard: true
    ) {
      NightSummaryView(session: session, day: summary.day)
    }
    // 44 pt with one line of value, as a `.card` button (its 20 pt line
    // is `InsightLink`'s `minHeight`).
    .rowPadding(10)
  }
}

enum WeeklyReviewMetrics {
  /// Under the title, open or closed (it was 4 open, 16 closed).
  static let titleGap: CGFloat = 4
  /// Closed, the card's bottom: the title row's 4 + 2 and this 12, the 16 + 2 it had.
  static let closedRest: CGFloat = 12
}

/// Last week at a glance (Today on Mondays, and Insights).
struct WeeklyReviewCard: View {
  let r: WeeklyReview
  /// Settings → Gym → Gym frequency.
  let frequency: Int
  var bare = false
  var open: (() -> Void)? = nil

  /// On Today the card closes on its title (the user's request, 2026-11-16),
  /// open again each time Today opens; its numbers open Insights.
  @State private var expanded = true

  var body: some View {
    if bare {
      rowsView
    } else {
      // The title inside the card.
      Section {
        if let open {
          // The title's row keeps one height open and closed: its bottom
          // padding went 16 → 4 as it opened, and the List, animating that,
          // moved the title down and back while the rows came in (the
          // user's find, 2026-12-08: "jumps a bit"). The 12 pt it lacks
          // closed is a clear row of its own, swapped for the rows.
          Button {
            Motion.toggle($expanded)
          } label: {
            title(chevron: true).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(expanded ? .isSelected : [])
          .listRowSeparator(.hidden)
          .rowPadding(top: 16, bottom: WeeklyReviewMetrics.titleGap)
          if expanded {
            Button(action: open) {
              rowsView.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
            .rowPadding(top: 0, bottom: 16)
          } else {
            Color.clear
              .frame(height: WeeklyReviewMetrics.closedRest)
              .listRowInsets(EdgeInsets())
              .listRowSeparator(.hidden)
              .environment(\.defaultMinListRowHeight, 0)
              .accessibilityHidden(true)
          }
        } else {
          VStack(alignment: .leading, spacing: 8) {
            title(chevron: false)
            rowsView
          }
          .rowPadding(16)
        }
      }
    }
  }

  private func title(chevron: Bool) -> some View {
    HStack(alignment: .firstTextBaseline) {
      CardTitle("Last week review")
      Spacer()
      Text("\(Format.dayMonth(r.from))–\(Format.dayMonth(r.to))").font(.xs).foregroundStyle(.secondary).monospacedDigit()
      if chevron { Chevron(open: expanded) }
    }
  }

  /// Grouped value rows, two lines on each side (2026-11-26).
  private var rowsView: some View { ValueRows(groups: groups) }

  private typealias Row = ValueRow

  private static func onDays(_ n: Int) -> String { "on \(n) day\(n == 1 ? "" : "s")" }

  /// Food; body and Gym; sleep; substances (no group headings).
  private var groups: [[Row]] {
    let food = [
      Row(
        label: "Calories", value: r.avgKcal.map { "\(Format.metric($0)) kcal/day" } ?? "—",
        labelNote: r.kcalTarget.map { "goal avg \(Format.metric($0)) kcal" }),
      Row(
        label: "Protein", value: r.avgProtein.map { "\(Format.metric($0)) g/day" } ?? "—",
        labelNote: r.proteinTarget.map { "target \(Format.metric($0)) g" }),
    ]
    var body = [
      Row(label: "Trend weight", value: r.weightChangeKg.map { "\(Format.signed($0, 1)) kg" } ?? "—"),
      Row(
        label: "Gym", value: "\(r.gym)/\(frequency)",
        note: r.gym >= frequency ? "goal met ✓" : r.gym >= Today.gymStreakMin(frequency: frequency) ? "streak kept" : nil),
    ]
    if let photos = r.photos { body.append(Row(label: "Progress photos", value: photos ? "taken ✓" : "missed")) }
    let hrv = r.avgHrv.map { "HRV \(Format.num($0, 0)) ms" }
    let sleep =
      r.avgSleep.map { Row(label: "Sleep score", value: Format.metric($0), note: hrv) }
      ?? Row(
        label: "Sleep", value: r.avgAsleepMin.map { "\(Format.hoursMinutes($0))/night" } ?? "—",
        note: r.hrvSource.flatMap { s in hrv.map { "\($0) (\(s.label))" } })
    var out = [food, body, [sleep]]
    if let a = r.alcohol, let n = r.nicotine, let c = r.caffeine {
      out.append([
        Row(
          label: "Alcohol", value: a.days > 0 ? "\(Format.num(a.standardDrinks, 1)) standard drinks" : "none",
          note: a.days > 0 ? Self.onDays(a.days) : nil),
        Row(
          label: "Nicotine", value: n.days > 0 ? Format.unitCounts(n.byUnit) : "none",
          note: n.days > 0 ? Self.onDays(n.days) : nil),
        Row(
          label: "Caffeine", value: c.days > 0 ? "\(Format.metric(c.avgMg)) mg/day" : "none",
          note: c.days > 0 ? Self.onDays(c.days) : nil),
      ])
      // The totals above are of what was logged (skip-day plan step 4).
      if r.substancesNotLogged > 0 {
        let n = r.substancesNotLogged
        out[out.count - 1].append(Row(label: "Substances", value: "\(n) day\(n == 1 ? "" : "s") not logged"))
      }
    }
    return out
  }
}
