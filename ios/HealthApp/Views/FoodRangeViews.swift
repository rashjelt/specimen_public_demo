// Food's Week and Month (steps 4a and 4b): the
// week's calories against its
// days' goals with the chart and days, the month's calendar coloured
// against each day's goal, averages per logged day and earlier weeks or
// months compared ("vs goal"). The figures: HealthCore's FoodRangeFigures.
import Charts
import HealthCore
import HealthData
import SwiftUI

private let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

struct WeekPanel: View {
  let home: FoodHome
  let day: String
  let pick: (String) -> Void

  var body: some View {
    let days = home.days
    let goal = home.goal.total
    let w = Nutrition.summarizeWeek(days, day, goal: goal)
    let weeks = FoodRangeFigures.weeks(days, w, day: day, goal: goal)
    let perKg = w.range.avgProtein.flatMap { Nutrition.proteinPerKg($0, home.trendKg) }
    let proteinSub: String? =
      perKg.map { "\(Format.num($0, 1)) g/kg" } ?? home.targets.dailyProteinG.map { "target \(Format.metric(Double($0))) g" }
    Section {
      HStack(alignment: .firstTextBaseline) {
        Text("Week \(w.week), \(Format.dayMonth(w.weekStart))–\(Format.dayMonth(FoodDay.addDays(w.weekStart, 6)))")
          .fontWeight(.semibold)
        Spacer()
        Text("\(w.range.daysLogged)/7 days logged").font(.sm).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 6) {
        LabeledContent("Calories this week") {
          Text("\(Format.metric(w.range.totalKcal)) / \(Format.metric(w.weeklyTarget)) kcal").fontWeight(.semibold).monospacedDigit()
        }
        .fontWeight(.medium)
        ProgressBar(value: w.range.totalKcal, target: w.weeklyTarget, overflow: true)
        if let left = w.remainingKcal {
          Text(left >= 0 ? "\(Format.metric(left)) kcal not yet eaten" : "\(Format.metric(-left)) kcal over the weekly goal")
            .font(.xs)
            .foregroundStyle(.secondary)
        }
      }
      WeekChart(week: w, day: day, today: home.today, baseGoal: FoodRangeFigures.goalWithoutActivity(goal), pick: pick)
      WeekDays(week: w, day: day, today: home.today, pick: pick)
    }
    AverageStats(
      r: w.range, kcalLabel: "Avg kcal / day", kcalSub: FoodRangeFigures.dailyTarget(w.range).map { "goal avg \(Format.metric($0))" },
      proteinSub: proteinSub,
      fiberSub: w.range.avgFiber != nil ? Nnr.fibreAimText(home.sex) : "add fiber to labels")
    CompareTable(
      title: "Compare weeks (averages per logged day)", unit: "Wk",
      rows: weeks.map { ($0.range, "\($0.week)") }, current: w.weekStart
    ) { r in pick(min(r.to, home.today)) }
  }
}

/// The week's calories per day; tap a bar to open that day.
struct WeekChart: View {
  @Environment(\.accent) private var accent
  let week: WeekSummary
  let day: String
  let today: String
  let baseGoal: Double?
  let pick: (String) -> Void

  private struct Bar: Identifiable {
    let id: String
    let label: String
    let kcal: Double
  }

  var body: some View {
    let bars = week.range.days.enumerated().map { i, d in
      Bar(id: d.day, label: weekdays[i], kcal: jsRound(d.totals?.kcal ?? 0))
    }
    Chart {
      ForEach(bars) { b in
        BarMark(x: .value("Day", b.label), y: .value("kcal", b.kcal))
          .foregroundStyle(accent.opacity(b.id == day ? 1 : 0.55))
          .cornerRadius(6)
      }
      if let baseGoal {
        RuleMark(y: .value("Goal", baseGoal))
          .foregroundStyle(.secondary)
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading) { v in
        AxisValueLabel { Text(Format.metric(v.as(Double.self))) }
      }
    }
    .chartXSelection(value: selection)
    .frame(height: 160)
  }

  private var selection: Binding<String?> {
    Binding(
      get: { nil },
      set: { label in
        guard let label, let i = weekdays.firstIndex(of: label) else { return }
        let d = FoodDay.addDays(week.weekStart, i)
        if d <= today { pick(d) }
      })
  }
}

/// Mon–Sun: kcal, protein, carbs; tap a day to open it.
struct WeekDays: View {
  let week: WeekSummary
  let day: String
  let today: String
  let pick: (String) -> Void

  var body: some View {
    Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 6) {
      GridRow {
        Text("Day").gridColumnAlignment(.leading)
        Text("kcal")
        Text("Protein")
        Text("Carbs")
      }
      .font(.xs)
      .foregroundStyle(.secondary)
      ForEach(Array(week.range.days.enumerated()), id: \.element.day) { i, d in
        row(i, d)
      }
    }
    .font(.sm)
    .monospacedDigit()
  }

  private func row(_ i: Int, _ d: RangeSummary.Day) -> some View {
    GridRow {
      Text("\(weekdays[i]) \(Format.dayMonth(d.day))").gridColumnAlignment(.leading)
      HStack(spacing: 3) {
        Text(d.totals.map { Format.metric($0.kcal) } ?? "—")
        if let t = d.target, d.day <= today {
          Text("/ \(Format.metric(t))").font(.xs).foregroundStyle(.secondary)
        }
      }
      Text(d.totals.map { "\(Format.metric($0.protein)) g" } ?? "—")
      Text(d.totals.map { "\(Format.metric($0.carbs)) g" } ?? "—")
    }
    .fontWeight(d.day == day ? .semibold : .regular)
    .foregroundStyle(d.day > today ? .secondary : .primary)
    .contentShape(Rectangle())
    .onTapGesture { if d.day <= today { pick(d.day) } }
  }
}

struct MonthPanel: View {
  let home: FoodHome
  let day: String
  let pick: (String) -> Void

  var body: some View {
    let days = home.days
    let goal = home.goal.total
    let m = Nutrition.summarizeMonth(days, day, goal: goal)
    let dailyTarget = FoodRangeFigures.dailyTarget(m)
    let soFar = FoodRangeFigures.monthSoFar(m, today: home.today)
    let elapsed = soFar.elapsed
    let targetSoFar = soFar.goalSoFar
    let perKg = m.avgProtein.flatMap { Nutrition.proteinPerKg($0, home.trendKg) }
    let months = FoodRangeFigures.months(days, m, day: day, goal: goal)
    Section {
      HStack(alignment: .firstTextBaseline) {
        Text(FoodDay.monthName(m.from)).fontWeight(.semibold)
        Spacer()
        Text("\(m.daysLogged)/\(elapsed) days logged").font(.sm).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 6) {
        MonthCalendar(month: m, day: day, today: home.today, pick: pick)
        MonthLegend()
      }
      VStack(alignment: .leading, spacing: 6) {
        LabeledContent("Calories so far") {
          Text("\(Format.metric(m.totalKcal)) / \(Format.metric(targetSoFar)) kcal").fontWeight(.semibold).monospacedDigit()
        }
        .fontWeight(.medium)
        ProgressBar(value: m.totalKcal, target: targetSoFar, overflow: true)
        Text("Goal for the \(elapsed) day\(elapsed == 1 ? "" : "s") so far; unlogged days count as 0 here.")
          .font(.xs)
          .foregroundStyle(.secondary)
      }
    }
    AverageStats(
      r: m, kcalLabel: "Avg kcal / logged day", kcalSub: dailyTarget.map { "goal avg \(Format.metric($0))" }, proteinSub: perKg.map { "\(Format.num($0, 1)) g/kg" }, fiberSub: nil)
    CompareTable(
      title: "Compare months (averages per logged day)", unit: "Month",
      rows: months.map { ($0, String(FoodDay.monthName($0.from).prefix(3))) }, current: m.from
    ) { r in pick(min(r.to, home.today)) }
  }
}

/// The month's days with their calories, Monday first.
struct MonthCalendar: View {
  @Environment(\.accent) private var accent
  let month: RangeSummary
  let day: String
  let today: String
  let pick: (String) -> Void

  var body: some View {
    // Blanks before day 1 (1.1.2024 was a Monday).
    let lead = (WeightTrend.daysBetween("2024-01-01", month.from) % 7 + 7) % 7
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
      ForEach(weekdays, id: \.self) { Text($0).font(.tiny.weight(.medium)).foregroundStyle(.secondary) }
      ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 1) }
      ForEach(month.days, id: \.day) { d in cell(d) }
    }
  }

  private func cell(_ d: RangeSummary.Day) -> some View {
    Button {
      pick(d.day)
    } label: {
      VStack(spacing: 1) {
        Text("\(Int(d.day.suffix(2)) ?? 0)").font(.xs.weight(.semibold))
        Text(d.totals.map { Format.metric($0.kcal) } ?? "—").font(.tiny).monospacedDigit()
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 4)
      .foregroundStyle(d.totals == nil ? .secondary : .primary)
      .background(tone(d), in: RoundedRectangle(cornerRadius: 8))
      .overlay {
        if d.day == day { RoundedRectangle(cornerRadius: 8).stroke(accent, lineWidth: 2) }
      }
    }
    .buttonStyle(.plain)
    .disabled(d.day > today)
    .opacity(d.day > today ? 0.3 : 1)
  }

  /// Red over 110 % of the day's goal, green within ±10 %, orange under.
  private func tone(_ d: RangeSummary.Day) -> Color {
    guard let kcal = d.totals?.kcal, let t = d.target, t > 0 else { return Theme.background }
    let ratio = kcal / t
    return ratio > 1.1 ? Self.over : ratio >= 0.9 ? Self.inGoal : Self.under(accent)
  }

  static let inGoal = Color.protein.opacity(0.2)
  static let over = Color.over.opacity(0.2)
  static func under(_ accent: Color) -> Color { accent.opacity(0.15) }
}

/// The calendar's three tints, each a square with its word (11a, 2026-11-24).
struct MonthLegend: View {
  @Environment(\.accent) private var accent

  var body: some View {
    HStack(spacing: MonthLegendMetrics.between) {
      item(MonthCalendar.inGoal, "in ±10\u{a0}% of goal")
      item(MonthCalendar.under(accent), "under")
      item(MonthCalendar.over, "over")
    }
    .font(.tiny)
    .foregroundStyle(.secondary)
  }

  private func item(_ color: Color, _ word: String) -> some View {
    HStack(spacing: MonthLegendMetrics.toWord) {
      RoundedRectangle(cornerRadius: MonthLegendMetrics.corner).fill(color)
        .frame(width: MonthLegendMetrics.square, height: MonthLegendMetrics.square)
      Text(word).lineLimit(1)
    }
  }
}

enum MonthLegendMetrics {
  /// A square about the height of `.tiny`'s capitals.
  static let square: CGFloat = 10
  /// Small corners, as Insights' bars have.
  static let corner: CGFloat = 2
  static let toWord: CGFloat = 4
  static let between: CGFloat = 12
}

/// Averages per logged day: kcal, protein, carbs, fiber and meal times.
struct AverageStats: View {
  let r: RangeSummary
  let kcalLabel: String
  var kcalSub: String?
  var proteinSub: String?
  var fiberSub: String?

  var body: some View {
    let g = { (x: Double?) in x.map { "\(Format.metric($0)) g" } ?? "—" }
    Section {
      LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
        Stat(label: kcalLabel, value: Format.metric(r.avgKcal), sub: kcalSub)
        Stat(label: "Avg protein / day", value: g(r.avgProtein), sub: proteinSub)
        Stat(label: "Avg carbs / day", value: g(r.avgCarbs))
        Stat(label: "Avg fiber / day", value: g(r.avgFiber), sub: fiberSub)
        Stat(label: "Avg first meal", value: r.avgFirstMin.map { Format.minutesClock($0) } ?? "—")
        Stat(label: "Avg last meal", value: r.avgLastMin.map { Format.minutesClock($0) } ?? "—")
        Stat(label: "Avg eating window", value: r.avgWindowMin.map { Format.hoursMinutes($0) } ?? "—")
      }
    }
  }
}

struct Stat: View {
  let label: String
  let value: String
  var sub: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label).font(.xs).foregroundStyle(.secondary)
      Text(value).font(.lg.weight(.semibold)).monospacedDigit()
      if let sub { Text(sub).font(.xs).foregroundStyle(.secondary) }
    }
  }
}

/// Recent weeks or months side by side (averages per logged day).
struct CompareTable: View {
  let title: String
  let unit: String
  let rows: [(RangeSummary, String)]
  let current: String
  let pick: (RangeSummary) -> Void

  var body: some View {
    // "vs goal" only once there are targets.
    let showVs = rows.contains { $0.0.rangeTarget != nil }
    Section(title) {
      Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 6) {
        GridRow {
          Text(unit).gridColumnAlignment(.leading)
          Text("kcal")
          if showVs { Text("vs goal") }
          Text("Protein")
          Text("Carbs")
          Text("Window")
        }
        .font(.xs)
        .foregroundStyle(.secondary)
        ForEach(rows, id: \.0.from) { r, label in
          row(r, label, showVs: showVs)
        }
      }
      .font(.sm)
      .monospacedDigit()
    }
  }

  private func row(_ r: RangeSummary, _ label: String, showVs: Bool) -> some View {
    let vs = FoodRangeFigures.vsGoal(r)
    let window = r.avgWindowMin.map(Format.hoursMinutes)
    return GridRow {
      HStack(spacing: 3) {
        Text(label)
        Text("\(r.daysLogged)d").font(.xs).foregroundStyle(.secondary)
      }
      .gridColumnAlignment(.leading)
      Text(Format.metric(r.avgKcal))
      if showVs { Text(vs.map { Format.signed($0, 0) } ?? "—") }
      Text(r.avgProtein.map { Format.metric($0) } ?? "—")
      Text(r.avgCarbs.map { Format.metric($0) } ?? "—")
      Text(window ?? "—")
    }
    .fontWeight(r.from == current ? .semibold : .regular)
    .contentShape(Rectangle())
    .onTapGesture { pick(r) }
  }
}
