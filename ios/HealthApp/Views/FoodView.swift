// Food (steps 4a and 4b): Day · Week · Month with ‹ › (tap the title for today),
// Goal, Library and Export in the ⋯ menu at the top; the day's calories against its goal (tap
// for how the goal is made) and protein with g/kg, alcohol's calories, the
// fasting-day switch, Micronutrients (its own screen), first
// and last meal time (±30 min), + Add food, Suggest a meal (today) and the
// day's meals (tap to edit; DayMeals.swift). The goal you see today is kept
// in daily_goals while Food is on screen.
import HealthCore
import HealthData
import SwiftUI

enum FoodRange: String, CaseIterable, Identifiable {
  case day, week, month
  var id: String { rawValue }
  var label: String { rawValue.capitalized }
}

/// What the Food sheet shows: Add food (and what it opens), or a logged meal.
enum FoodSheet: Identifiable {
  case add(day: String)
  case edit(entryId: String)
  case suggest
  var id: String {
    switch self {
    case .add(let d): "add:\(d)"
    case .edit(let e): "edit:\(e)"
    case .suggest: "suggest"
    }
  }
}

struct FoodView: View {
  let session: UserSession
  /// A day another tab asks Food to open; cleared once shown.
  @Binding var openDay: String?
  @State private var home: FoodHome?
  @State private var picked: String?
  @State private var range: FoodRange = .day
  @State private var sheet: FoodSheet?
  @State private var error: String?
  @State private var goalsDay: String?
  @State private var showLibrary = false
  @State private var showExport = false
  @State private var microsDay: String?
  /// Food's readout stopped before its first value (answer 10a).
  @State private var unreadable = false

  var body: some View {
    TabScreen(title: "Food", session: session) {
      if let home {
        MoreMenu {
          Button("Goal", systemImage: "target") { goalsDay = home.today }
          Button("Library", systemImage: "books.vertical") { showLibrary = true }
          Button("Export", systemImage: "square.and.arrow.up") { showExport = true }
          DayMarkMenuItem(day: min(picked ?? home.today, home.today))
        }
        .navigationDestination(item: $goalsDay) { FoodGoalsView(session: session, first: home, day: $0) }
        .navigationDestination(isPresented: $showLibrary) { FoodLibraryView(session: session, first: home) }
        .navigationDestination(isPresented: $showExport) { FoodExportView(session: session, today: home.today) }
        .navigationDestination(item: $microsDay) { DayMicrosView(session: session, first: home, day: $0) }
      }
    } content: {
      if let home {
        let today = home.today
        let day = min(picked ?? today, today)
        Section {
          WebSegmented(selection: $range, options: FoodRange.allCases.map { ($0, $0.label) })
        }
        .bareRow()
        Section {
          RangeNavigator(range: range, day: day, today: today) { picked = $0 }
        }
        if let error { Section { Text(error).foregroundStyle(.red) } }
        switch range {
        case .day:
          FoodDayPanel(
            session: session, home: home, day: day, onAdd: { sheet = .add(day: day) },
            onOpen: { sheet = .edit(entryId: $0.id) }, onGoal: { goalsDay = day }, onMicros: { microsDay = day },
            onSuggest: { sheet = .suggest },
            onError: { error = $0 })
        case .week:
          WeekPanel(home: home, day: day) { picked = $0; range = .day }
        case .month:
          MonthPanel(home: home, day: day) { picked = $0; range = .day }
        }
      } else if unreadable {
        Section { UnreadableLine() }
      }
    }
    .onChange(of: openDay, initial: true) {
      guard let day = openDay else { return }
      picked = day
      range = .day
      openDay = nil
    }
    .task {
      let failed = await ReadoutFeed.run(session.readouts.foodHome(), name: "food", hadValue: home != nil) { value in
        home = value
        session.keepGoal(value.goal.snapshot(today: value.today))
      }
      if failed { unreadable = true }
    }
    .sheet(item: $sheet) { s in
      if let home {
        switch s {
        case .add(let day):
          AddFoodSheet(session: session, home: home, day: day) { sheet = nil }.dayMarks(session)
        case .edit(let id):
          if let entry = home.entries.first(where: { $0.id == id }) {
            EditEntrySheet(session: session, home: home, entry: entry) { sheet = nil }
          }
        case .suggest:
          SuggestSheet(session: session, home: home) { sheet = nil }.dayMarks(session)
        }
      }
    }
  }
}

/// "‹ Today ›", "‹ Week of Sat 1.11. ›", "‹ November 2026 ›"; never past today.
struct RangeNavigator: View {
  let range: FoodRange
  let day: String
  let today: String
  let go: (String) -> Void

  var body: some View {
    HStack {
      Button {
        go(step(-1))
      } label: {
        Text("‹").font(.xl).frame(width: 40, height: 40)
      }
      .accessibilityLabel("Previous")
      Spacer()
      Button {
        go(today)
      } label: {
        // One centre for the old and new words while they swap.
        ZStack {
          Text(title).id(title).transition(Motion.textSwap)
        }
      }
      .fontWeight(.semibold)
      .foregroundStyle(.primary)
      Spacer()
      Button {
        go(step(1))
      } label: {
        Text("›").font(.xl).frame(width: 40, height: 40)
      }
      .accessibilityLabel("Next")
      .disabled(day >= today)
    }
    .buttonStyle(.borderless)
    .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
  }

  private var title: String {
    switch range {
    case .day: day == today ? "Today" : Format.dayLabel(day)
    case .week: "Week of \(Format.dayLabel(day))"
    case .month: FoodDay.monthName(day)
    }
  }

  private func step(_ dir: Int) -> String {
    let d: String
    switch range {
    case .day: d = FoodDay.addDays(day, dir)
    case .week: d = FoodDay.addDays(day, 7 * dir)
    case .month: d = FoodDay.addMonths(day, dir)
    }
    return min(d, today)
  }
}

/// The day: totals, micronutrients, meal times, + Add food and the meals.
struct FoodDayPanel: View {
  let session: UserSession
  let home: FoodHome
  let day: String
  let onAdd: () -> Void
  let onOpen: (LoggedEntry) -> Void
  let onGoal: () -> Void
  let onMicros: () -> Void
  let onSuggest: () -> Void
  let onError: (String) -> Void
  @Environment(\.dayMarks) private var marks

  var body: some View {
    let entries = home.entries.filter { $0.day == day }
    let summary = home.days[day]
    let totals = summary?.totals ?? .zero
    let goal = home.goal.total(day)
    Section {
      VStack(alignment: .leading, spacing: 12) {
        // A tap opens how the day's goal is made; nothing here changes.
        Button(action: onGoal) {
          BarRow(
            label: "Calories", value: "\(Format.metric(totals.kcal)) / \(Format.metric(goal)) kcal",
            note: goal == nil ? "Set targets in Goal" : nil
          ) {
            ProgressBar(value: totals.kcal, target: goal)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        BarRow(
          label: "Protein",
          value: "\(Format.metric(totals.protein)) / \(Format.metric(home.targets.dailyProteinG.map(Double.init))) g",
          note: Nutrition.proteinPerKg(totals.protein, home.trendKg).map { "\(Format.num($0, 1)) g/kg body weight" }
        ) {
          ProgressBar(value: totals.protein, target: home.targets.dailyProteinG.map(Double.init), color: .protein, redOver: false)
        }
        if let s = summary, s.alcoholG > 0 {
          Text("incl. \(Format.metric(Nutrition.alcoholKcal(s.alcoholG))) kcal from alcohol")
            .font(.xs)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .padding(.top, -8)
        }
        // The rest in the Finnish label's order (2026-11-13); protein has
        // its goal bar above.
        HStack {
          Text("Fat \(Format.metric(totals.fat)) g")
          Spacer()
          Text("Carbs \(Format.metric(totals.carbs)) g")
          if let fiber = totals.fiber {
            Spacer()
            Text("Fiber \(Format.metric(fiber)) g")
          }
        }
        .font(.sm)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        if marks.mark(on: day)?.food == true {
          Divider()
          DayMarkNotLogged(session: session, day: day, food: true, onError: onError)
        } else if Nutrition.canBeFasting(summary) {
          Divider()
          let fasted = summary?.fasted ?? false
          Toggle(
            isOn: Binding(
              get: { fasted },
              set: { on in
                do {
                  try session.write { try $0.setFoodDayMark(day: day, status: on ? .fasted : .notLogged) }
                } catch {
                  onError("Couldn't save on this phone: \(error)")
                }
              })
          ) {
            VStack(alignment: .leading, spacing: 2) {
              Text("Fasting day")
              Text(
                fasted
                  ? "Counted as a logged day with these calories." : "Up to \(Format.num(Nutrition.fastingMaxKcal, 0)) kcal and no meal: not logged, unless you fasted."
              )
              .font(.xs)
              .foregroundStyle(.secondary)
            }
          }
          .font(.sm)
        }
      }
      .rowPadding(16)
    }
    DayMicros(entries: entries, open: onMicros)
    MealTimes(
      session: session, entries: entries.filter { !$0.isNonMeal }, openEnd: home.nightOn && day == home.today,
      onError: onError)
    Section {
      VStack(spacing: 8) {
        Button("+ Add food\(day == home.today ? "" : " to \(Format.dayLabel(day))")", action: onAdd)
          .buttonStyle(.accentFill)
        if day == home.today, goal != nil {
          Button("Suggest a meal", action: onSuggest).buttonStyle(.card)
        }
      }
    }
    .bareRow()
    DayMeals(home: home, entries: entries, onOpen: onOpen)
  }
}

extension Color {
  /// The protein and "on target" green (#30a46c).
  static let protein = Color(red: 0x30 / 255, green: 0xa4 / 255, blue: 0x6c / 255)
  static let over = Color(red: 0xe5 / 255, green: 0x48 / 255, blue: 0x4d / 255)
}

/// A progress bar: red when 5 % over (unless `redOver` is false, as for
/// protein); empty without a target. With `overflow`, a bar past its target
/// spans the whole amount instead: a tick marks the target and only the part
/// past it turns red (a week's or month's total, where the scale matters).
struct ProgressBar: View {
  @Environment(\.accent) private var accent
  let value: Double
  let target: Double?
  var color: Color?
  var redOver = true
  var overflow = false

  var body: some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.background)
        if let target, target > 0 {
          let red = redOver && OverTarget.isOver(value: value, target: target)
          if overflow && value > target {
            let tick = g.size.width * target / value
            HStack(spacing: 0) {
              Rectangle().fill(color ?? accent).frame(width: tick)
              Rectangle().fill(red ? Color.over : color ?? accent)
            }
            .clipShape(Capsule())
            // Positioned, not offset: a taller child would grow the ZStack and shift the bar down.
            Rectangle().fill(.primary).frame(width: 2, height: g.size.height + 6)
              .position(x: tick, y: g.size.height / 2)
          } else {
            Capsule()
              .fill(red ? AnyShapeStyle(Color.over) : AnyShapeStyle(color ?? accent))
              .frame(width: g.size.width * min(1, value / target))
          }
        }
      }
    }
    .frame(height: 10)
  }
}

/// The label and its value (bold) over a bar, a note under it.
struct BarRow<Bar: View>: View {
  let label: String
  let value: String
  var note: String?
  @ViewBuilder let bar: () -> Bar

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        Text(label).fontWeight(.medium)
        Spacer()
        Text(value).font(.sm.weight(.semibold)).monospacedDigit()
      }
      bar()
      if let note { Text(note).font(.xs).foregroundStyle(.secondary).padding(.top, 2) }
    }
  }
}

/// "µ?" next to an ingredient without its micronutrients (Settings → Food).
struct MicrosMissing: View {
  @Environment(\.accent) private var accent
  var body: some View {
    Text("µ?")
      .font(.tiny.weight(.semibold))
      .padding(.horizontal, 3)
      .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
      .foregroundStyle(.tint)
      .accessibilityLabel("Missing micronutrients")
  }
}
