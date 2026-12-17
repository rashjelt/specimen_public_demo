// Today (step 6a): the fasting
// question the morning after a 0–50 kcal day, the profile prompt, calories
// against today's goal with what's left, protein with g/kg, the readiness
// note, last night from Oura with HRV vs your normal, the
// gym and food-log streaks, and this week's calories. Cards open the tab
// they summarise. The goal you see is kept in daily_goals while Today is on
// screen, as on Food. Step 6b: the AM/PM supplements card, the morning after
// a night out (its end and the night's drinks) and the Monday review
// (TodayMorningViews.swift).
import HealthCore
import HealthData
import SwiftUI

struct TodayView: View {
  let session: UserSession
  /// Opens another tab ("food", "train"); `foodDay` opens Food on that day.
  let go: (_ tab: String, _ foodDay: String?) -> Void
  @State private var error: String?
  /// After "Not logged" (skip-day plan step 4): the day whose substances
  /// the card asks about next. Kept only while Today is on screen: the
  /// food answer is already saved.
  @State private var substancesAsk: String?
  @Environment(\.openSettings) private var openSettings
  /// Insights, a sheet over Today as Settings is.
  @State private var showInsights = false
  #if DEBUG
    /// Read-only Simulator checks open a night's summary without tapping
    /// (SIMCTL_CHILD_SPECIMEN_NIGHT=2026-11-21).
    @State private var debugNight: String?
  #endif

  var body: some View {
    TabScreen(title: "Today", session: session, settings: true) {
      Button("Insights") { showInsights = true }
        .buttonStyle(.pill)
        #if DEBUG
          .navigationDestination(item: $debugNight) { NightSummaryView(session: session, day: $0) }
          .onAppear {
            if ProcessInfo.processInfo.environment["SPECIMEN_TAB"] == "insights" {
              showInsights = true
            }
            debugNight = ProcessInfo.processInfo.environment["SPECIMEN_NIGHT"]
          }
        #endif
    } content: {
      Observed(values: session.readouts.todayHome) { t in
        if let due = t.photoDay { PhotoDayRow(session: session, today: t.day, due: due, write: write) }
        if let day = substancesAsk {
          SubstancesTooQuestion(day: day, answer: substancesAnswer)
        } else if let kcal = t.fastingKcal {
          FastingQuestion(day: FoodDay.addDays(t.foodDay, -1), kcal: kcal, answer: answer, logInstead: { go("food", $0) })
        }
        if let error { Section { Text(error).foregroundStyle(.red) } }
        if !t.profileComplete {
          // A new account's one thing to do: Today's only accent fill, until
          // the profile is saved. Settings opens with Profile first.
          Section {
            Button("Fill in your profile") { openSettings() }
              .buttonStyle(.accentFill)
              .accessibilityIdentifier("today.profilePrompt")
          }
          .bareRow()
        }
        CaloriesCard(t: t) { go("food", nil) }
          .task(id: t.snapshot) { session.keepGoal(t.snapshot) }
        ProteinCard(t: t) { go("food", nil) }
        // One Observed with the clock in it: an Observed inside another left
        // an empty row (a black gap) when the list had nothing to show.
        Observed(values: { TodaySupplements.clocked(session.readouts.substancesHome()) }) { c in
          TodaySupplements(home: c.value, now: c.now, amUntil: t.amUntil, pmFrom: t.pmFrom, write: tapWrite)
        }
        if let hrv = t.hrv, Readiness.note(hrv).trendLow {
          Section { ReadinessNote(status: hrv, context: .today) }
        }
        if let night = t.lastNight {
          Section {
            if let end = t.nightEnd { NightEndLine(night: end) { confirm(end.id, $0, $1) }.id(end.id) }
            LastNightCard(night: night).rowPadding(16)
          }
          // View night summary belongs to this card: 8 pt under it.
          .listSectionSpacing(.custom(t.morning == nil ? 16 : startGap))
          if let m = t.morning { Section { NightNumbers(session: session, summary: m) } }
        } else {
          if let end = t.nightEnd {
            Section { NightEndLine(night: end) { confirm(end.id, $0, $1) }.id(end.id) }
              .listSectionSpacing(.custom(t.morning == nil ? 16 : startGap))
          }
          if let m = t.morning { Section { NightNumbers(session: session, summary: m) } }
          if t.morning == nil {
            Section {
              Text(t.missingNight).font(.sm).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            }
          }
        }
        Section {
          HStack(spacing: 12) {
            let gym = t.gym(frequency: session.gymFrequency)
            StatTile(
              label: "Gym", done: t.trainedToday, value: "\(gym.thisWeek)/\(session.gymFrequency)",
              pills: (gym.thisWeek, session.gymFrequency), line: Self.gymLine(streak: gym.streak, frequency: session.gymFrequency)
            ) { go("train", nil) }
            StatTile(
              label: "Food log", done: t.loggedToday, value: "\(t.foodStreak)", unit: t.foodStreak == 1 ? "day" : "days",
              line: t.loggedToday ? "in a row" : t.foodStreak > 0 ? "Log today" : "Start today"
            ) { go("food", nil) }
          }
          // Both tiles as tall as the taller one.
          .fixedSize(horizontal: false, vertical: true)
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets())
        }
        if let target = t.week.range.rangeTarget {
          Section {
            Button {
              go("food", nil)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                  CardTitle("Calories this week")
                  Spacer()
                  Text("\(Format.metric(t.week.range.totalKcal)) / \(Format.metric(target)) kcal").font(.sm.weight(.semibold))
                }
                ProgressBar(value: t.week.range.totalKcal, target: target, overflow: true)
                Text("avg \(Format.metric(t.week.range.avgKcal)) kcal, \(Format.metric(t.week.range.avgProtein)) g protein")
                  .font(.xs)
                  .foregroundStyle(.secondary)
              }
              .monospacedDigit()
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .rowPadding(16)
          }
        }
        // Mondays: last week, at the bottom — the rest is about today. Off
        // in Settings → Today (2026-12-08).
        if session.weeklyReviewOn, let r = t.review { WeeklyReviewCard(r: r, frequency: session.gymFrequency) { showInsights = true } }
      }
    }
    .sheet(isPresented: $showInsights) { InsightsView(session: session) }
  }

  private func write(_ change: (LocalDatabase) throws -> Void) {
    error = session.save(change).error
  }

  /// A supplement tick's write, off the main thread (`TapWrite`).
  private func tapWrite(_ change: @escaping @Sendable (LocalDatabase) throws -> Void) async -> Bool {
    error = await session.saveOffMain(change)
    return error == nil
  }

  /// The morning-after answer: OK, a new end time, or no sleep.
  private func confirm(_ id: String, _ action: String, _ endAt: String?) {
    write { try $0.confirmNight(id: id, action: action, endAt: endAt) }
  }

  /// "Not logged" stays the soft answer in food_day_marks (a meal logged
  /// later counts again); only once it saved does the card ask about
  /// substances. A failure keeps the question with the red line.
  private func answer(_ day: String, _ status: FoodDayMark) {
    do {
      try session.write { try $0.setFoodDayMark(day: day, status: status) }
      error = nil
      if status == .notLogged { withAnimation(Motion.change) { substancesAsk = day } }
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
    }
  }

  /// "Not logged either" marks the day for substances only; "They're
  /// complete" saves nothing more. A failure keeps this step on screen.
  private func substancesAnswer(_ day: String, _ notLogged: Bool) {
    do {
      if notLogged {
        try session.write { try $0.setDayMarks(from: day, to: day, food: false, substances: true) }
      }
      error = nil
      withAnimation(Motion.change) { substancesAsk = nil }
    } catch let e as InputError {
      self.error = e.description
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
    }
  }

  /// The Gym tile's line: the streak in weeks, or at 0 how a streak starts.
  static func gymLine(streak: Int, frequency: Int) -> String {
    if streak > 0 { return "\(streak) \(streak == 1 ? "week" : "weeks") in a row" }
    let min = Today.gymStreakMin(frequency: frequency)
    return min == 1 ? "1 session a week starts a streak" : "\(min) sessions a week start a streak"
  }
}

/// The morning after a food day with 0–50 kcal and no meal: fasted, or not logged?
struct FastingQuestion: View {
  let day: String
  let kcal: Double
  let answer: (String, FoodDayMark) -> Void
  let logInstead: (String) -> Void

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Yesterday: \(kcal < 1 ? "nothing logged" : "\(Format.metric(kcal)) kcal logged")").fontWeight(.medium)
          Text("Did you fast, or not log your food?").font(.sm).foregroundStyle(.secondary)
        }
        HStack(spacing: 8) {
          Button {
            answer(day, .fasted)
          } label: {
            Text("Fasted").frame(maxWidth: .infinity)
          }
          .buttonStyle(.chipAccent)
          Button {
            answer(day, .notLogged)
          } label: {
            Text("Not logged").frame(maxWidth: .infinity)
          }
          .buttonStyle(.chip)
        }
        Button("Log yesterday's food instead") { logInstead(day) }
          .font(.sm)
          .buttonStyle(.borderless)
      }
      .rowPadding(16)
    }
  }
}

/// Calories eaten vs today's goal and what's left (the breakdown is on Food → Goal).
struct CaloriesCard: View {
  let t: TodayHome
  let open: () -> Void

  var body: some View {
    Section {
      Button(action: open) {
        HStack(spacing: 16) {
          Ring(value: t.totals.kcal, target: t.goal?.total, size: 112, stroke: 11, lap: true) {
            Text(Format.metric(t.totals.kcal)).font(.xl.bold())
            Text("/ \(Format.metric(t.goal?.total)) kcal").font(.tiny).foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(Format.metric(t.totals.kcal)) of \(Format.metric(t.goal?.total)) kcal")
          VStack(alignment: .leading, spacing: 2) {
            CardTitle("Calories")
            if let left = t.left {
              HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Format.metric(abs(left))).font(.xl3.bold())
                Text("kcal").font(.base.weight(.semibold)).foregroundStyle(.secondary)
              }
              Text(left >= 0 ? "left to eat" : "over today's goal")
                .font(.sm.weight(.medium))
                .foregroundStyle(left < 0 ? Color.over : .primary)
            } else {
              Text("Set your targets in Food → ⋯ → Goal").font(.sm).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
        }
        .monospacedDigit()
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .rowPadding(16)
    }
  }
}

struct ProteinCard: View {
  let t: TodayHome
  let open: () -> Void

  var body: some View {
    Section {
      Button(action: open) {
        // The Calories card's layout at the protein ring's smaller size
        // (your ask, 2026-11-24): eaten / target inside, what's left beside.
        HStack(spacing: 16) {
          // Protein is a floor, not a budget: past it is green, never red.
          Ring(value: t.totals.protein, target: t.proteinTarget, size: 72, stroke: 8, color: .protein, redOver: false, lap: true) {
            Text(Format.metric(t.totals.protein)).font(.base.bold())
            Text("/ \(Format.metric(t.proteinTarget)) g").font(.tiny).foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(Format.metric(t.totals.protein)) of \(Format.metric(t.proteinTarget)) g protein")
          VStack(alignment: .leading, spacing: 2) {
            CardTitle("Protein")
            if let left = t.proteinLeft {
              HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Format.metric(abs(left))).font(.xl2.bold())
                Text("g").font(.sm.weight(.semibold)).foregroundStyle(.secondary)
              }
              Text(left >= 0 ? "left to eat" : "past the target")
                .font(.xs.weight(.medium))
                .foregroundStyle(left < 0 ? Color.protein : .primary)
            } else {
              Text("Set your targets in Food → ⋯ → Goal").font(.sm).foregroundStyle(.secondary)
            }
          }
          Spacer(minLength: 0)
        }
        .monospacedDigit()
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .rowPadding(16)
    }
  }
}

/// Last night: the big three, then a smaller row (Oura: asleep, lowest HR; and last meal → bed).
struct LastNightCard: View {
  let night: TodayNight

  var body: some View {
    let n = night.night
    let oura = n.source == .oura
    let tiles: [(value: String, label: String, sub: String?)] =
      (oura
        ? [(Self.value(n.readiness), "Readiness", nil), (Self.value(n.sleepScore), "Sleep", nil)]
        : [
          (n.asleepS.map { Format.num($0 / 3600, 1) } ?? "—", "Hours asleep", nil),
          (Self.value(n.lowestHr), "Resting HR", nil),
        ])
      + [(Self.value(n.hrv), "HRV", night.hrvPct.map { Format.pct($0) })]
    let details: [(value: String, label: String)] = [
      oura ? n.asleepS.map { (Format.hoursMinutes($0 / 60), "Asleep") } : nil,
      oura ? n.lowestHr.map { ("\(jsString($0)) bpm", "Lowest HR") } : nil,
      night.mealToBedMin.map { (Format.hoursMinutes($0), "Last meal → bed") },
    ].compactMap { $0 }
    VStack(spacing: 12) {
        HStack(alignment: .firstTextBaseline) {
          CardTitle("Last night")
          Spacer()
          if let s = n.bedtimeStart.flatMap(Timestamp.parse), let e = n.bedtimeEnd.flatMap(Timestamp.parse) {
            Text("\(Format.clock(s))–\(Format.clock(e))").font(.sm).foregroundStyle(.secondary)
          }
        }
        HStack(alignment: .top) {
          ForEach(tiles, id: \.label) { t in
            VStack(spacing: 2) {
              Text(t.value).font(.xl3.bold())
              // HRV's change sits on its label's line, so the three columns stay one height.
              HStack(spacing: 4) {
                Text(t.label)
                if let sub = t.sub { Text(sub).fontWeight(.medium).accessibilityLabel("\(sub) vs normal") }
              }
              .font(.xs)
              .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
          }
        }
        if !details.isEmpty {
          Divider()
          HStack(alignment: .top) {
            ForEach(details, id: \.label) { d in
              VStack(spacing: 2) {
                Text(d.value).fontWeight(.semibold)
                Text(d.label).font(.xs).foregroundStyle(.secondary)
              }
              .frame(maxWidth: .infinity)
            }
          }
        }
      }
      .monospacedDigit()
  }

  /// These numbers show as they come ("—" when missing).
  static func value(_ v: Double?) -> String { v.map(jsString) ?? "—" }
}
