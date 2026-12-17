// Body (step 2): the trend weight with its 7-day change, the weight
// entry, the raw-vs-trend chart with ranges, and the recent weigh-ins
// (swipe left to delete, tap a manual one to edit). Numbers from
// HealthCore's WeightTrend, words from Format. Progress
// photos: PhotoViews.swift (step 8b1).
import Charts
import HealthCore
import HealthData
import SwiftUI

struct BodyView: View {
  let session: UserSession
  /// After a grey-number Log weight (`UndoBar`).
  @State private var undo: UndoOffer?
  /// The weight form's red line: a refused value, a failed save or undo.
  @State private var weightError: String?
  /// While the Blood pressure screen is up.
  @State private var bloodPressureShown = false

  var body: some View {
    TabScreen(title: "Body", session: session) {
      Observed(values: session.readouts.body) { n in
        TrendSummary(points: n.points, latest: n.latest)
        WeightEntry(session: session, latest: n.latest, error: $weightError, undo: $undo)
        if !n.points.isEmpty { WeightChartSection(points: n.points) }
        if !n.recent.isEmpty { RecentWeighIns(session: session, rows: n.recent) }
        // Settings → Progress photos → Show Progress photos.
        if n.showPhotos { ProgressPhotosLink(session: session) }
        // Settings → Body → Track blood pressure. A card of its own opening
        // its screen: opened in place it was over a page (own screens step 6,
        // BloodPressureScreen.swift).
        if let bp = n.bloodPressure {
          Section {
            InsightLink(title: "Blood pressure", value: bp.readings.first.map { "\($0.systolic)/\($0.diastolic) mmHg" }) {
              BloodPressureScreen(session: session, first: bp)
                .onAppear { bloodPressureShown = true }
                .onDisappear { bloodPressureShown = false }
            }
            .accessibilityIdentifier("bp.open")
          }
        }
      }
    }
    .overlay(alignment: .bottom) {
      VStack(spacing: 0) {
        UndoBar(offer: $undo)
        // The overlay covers the tab's pushed screens too; Blood pressure's
        // has iOS's keyboard Done instead.
        if !bloodPressureShown { KeypadExit() }
      }
    }
  }
}

/// "Trend weight 80.4 kg", "▼ −0.4 kg in 7 days, last 80.6 kg today".
struct TrendSummary: View {
  let points: [TrendPoint]
  let latest: WeighInRow?

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Text("Trend weight").font(.sm.weight(.medium)).foregroundStyle(.secondary)
        if let trend = points.last?.trend {
          (Text(Format.num(trend, 1)).font(.xl4.weight(.bold))
            + Text(" kg").font(.xl.weight(.semibold)).foregroundStyle(.secondary))
            .monospacedDigit()
          Text(line).font(.sm).foregroundStyle(.secondary).monospacedDigit()
        } else {
          Text("No weigh-ins yet — log your first below.").foregroundStyle(.secondary)
        }
      }
      .rowPadding(16)
    }
  }

  private var line: String {
    let days = WeightTrend.changeDays
    var s = WeightTrend.change(points).map { "\(WeightTrend.changeLabel($0)) kg in \(days) days" }
      ?? "\(days)-day change shows after a week of data"
    if let latest, let at = latest.measuredAt {
      let when = FoodDay.dayKey(at) == FoodDay.dayKey(Date()) ? "today" : Format.shortDate(at)
      s += ", last \(Format.num(latest.kg, 1)) kg \(when)"
    }
    return s
  }
}

/// The weight form: a decimal keypad (comma or dot), the date (today
/// by default; an earlier day backfills it), Log weight. The button is
/// always ready: `WeighIn.tap` picks what a tap does (9c, 2026-11-24).
struct WeightEntry: View {
  let session: UserSession
  let latest: WeighInRow?
  @Binding var error: String?
  @Binding var undo: UndoOffer?
  @State private var text = ""
  /// nil = today (`NowDatePicker`).
  @State private var date: Date?
  @FocusState private var focused: Bool

  var body: some View {
    Section {
      HStack(spacing: 8) {
        TextField(latest.map { WeighIn.shown($0.kg) } ?? "kg", text: $text)
          .keyboardType(.decimalPad)
          .focused($focused)
          .font(.xl2.weight(.semibold))
          .monospacedDigit()
          .multilineTextAlignment(.center)
          .frame(width: 112)
          .padding(.vertical, 12)
          .chipBackground(radius: 12)
          .accessibilityLabel("Weight in kg")
        Text("kg").foregroundStyle(.secondary)
        Spacer()
        Button("Log weight", action: log)
          .buttonStyle(.accentFill)
          .fixedSize()
      }
      .rowPadding(top: 16, bottom: 8)
      NowDatePicker(picked: $date, components: .date) { Text("Date").foregroundStyle(.secondary) }
        .font(.sm)
        .rowPadding(top: 4, bottom: 16)
      if let error {
        Text(error).foregroundStyle(.red)
      }
    }
  }

  private func log() {
    let now = Date()
    let day = FoodDay.dayKey(date ?? now)
    let last = latest.map { (kg: $0.kg, day: $0.measuredAt.map { FoodDay.dayKey($0) }) }
    switch WeighIn.tap(typed: text, day: day, today: FoodDay.dayKey(now), latest: last) {
    case .reject(let line):
      error = line
    case .focusField:
      error = nil
      focused = true
    case .log(let kg, let fromShown):
      do {
        let id = try session.addWeight(kg: kg, day: day)
        text = ""
        date = nil
        error = nil
        focused = false
        if fromShown { offerUndo(id: id, kg: kg) }
      } catch {
        self.error = "Couldn't save on this phone: \(error)"
      }
    }
  }

  /// Undo takes the grey-number weigh-in back with the swipe's delete; a
  /// failure keeps the bar and shows the red line.
  private func offerUndo(id: String, kg: Double) {
    let session = session
    let redLine = $error
    undo = UndoOffer(id: id, text: "\(Format.num(kg, 1)) kg logged") {
      do {
        try session.deleteWeight(id: id)
        redLine.wrappedValue = nil
        return true
      } catch {
        redLine.wrappedValue = "Couldn't save on this phone: \(error)"
        return false
      }
    }
  }
}

/// A form's date (and time) that follows the clock until the user picks
/// one: a form built yesterday logged on yesterday (2026-11-21). nil =
/// now; the shown value refreshes every minute.
struct NowDatePicker<Label: View>: View {
  @Binding var picked: Date?
  let components: DatePickerComponents
  @ViewBuilder let label: () -> Label

  var body: some View {
    TimelineView(.everyMinute) { ctx in
      DatePicker(
        selection: Binding(get: { picked ?? ctx.date }, set: { picked = $0 }), in: ...Date(),
        displayedComponents: components, label: label
      )
      .environment(\.timeZone, FoodDay.timeZone)
    }
  }
}

/// Raw daily weigh-ins as faded dots, the trend as a bold accent line, over
/// 1M · 3M · 1Y · All (3M first). Touch the chart for a day's numbers.
struct WeightChartSection: View {
  let points: [TrendPoint]
  @State private var range: WeightTrend.Range = .quarter
  @State private var selected: Date?

  private var shown: [TrendPoint] { WeightTrend.inRange(points, range, today: FoodDay.dayKey(Date())) }

  var body: some View {
    Section {
      WebSegmented(selection: $range, options: WeightTrend.Range.allCases.map { ($0, $0.rawValue) }, inCard: true)
      .listRowSeparator(.hidden)
      if shown.count < 2 {
        Text("Log a few days to see your trend.")
          .font(.sm)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 20)
      } else {
        chart(shown).frame(height: 220)
      }
    }
  }

  /// A day key at UTC midnight, so gaps are spaced by days.
  private static func date(_ day: String) -> Date { Timestamp.parse("\(day)T00:00:00Z")! }
  private static let utc = TimeZone(identifier: "UTC")!

  private func chart(_ data: [TrendPoint]) -> some View {
    let y = WeightTrend.yDomain(data)
    let step = max(1, ((y.upperBound - y.lowerBound) / 4).rounded(.up))
    let pick = selected.flatMap { s in data.min { abs(Self.date($0.date).timeIntervalSince(s)) < abs(Self.date($1.date).timeIntervalSince(s)) } }
    return Chart {
      ForEach(data, id: \.date) { p in
        PointMark(x: .value("Day", Self.date(p.date)), y: .value("Weigh-in", p.kg))
          .foregroundStyle(Color.secondary.opacity(0.45))
          .symbolSize(24)
        LineMark(x: .value("Day", Self.date(p.date)), y: .value("Trend", p.trend))
          .foregroundStyle(.tint)
          .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
          .interpolationMethod(.monotone)
      }
      if let pick {
        RuleMark(x: .value("Day", Self.date(pick.date)))
          .foregroundStyle(Color(.separator))
          .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
            VStack(alignment: .leading, spacing: 2) {
              Text(Format.dayMonth(pick.date)).fontWeight(.medium)
              Text("Weigh-in \(Format.num(pick.kg, 1)) kg").foregroundStyle(.secondary)
              Text("Trend \(Format.num(pick.trend, 1)) kg").foregroundStyle(.tint)
            }
            .font(.xs)
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .cardBackground(radius: 10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(.separator)))
          }
      }
    }
    .chartYScale(domain: y)
    .chartXScale(domain: Self.date(data.first!.date)...Self.date(data.last!.date))
    .chartYAxis {
      AxisMarks(position: .leading, values: .stride(by: step)) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
        AxisValueLabel { if let v = value.as(Double.self) { Text(Format.num(v, 0)) } }
      }
    }
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 4)) { value in
        AxisValueLabel {
          if let d = value.as(Date.self) { Text(Format.dayMonth(FoodDay.dayKey(d, timeZone: Self.utc))) }
        }
      }
    }
    .chartXSelection(value: $selected)
    // A new range shows at once: animating every mark to it lagged (2026-11-21).
    .transaction(value: range) { $0.animation = nil }
  }
}

/// The last ten weigh-ins, closed until tapped. Swipe left
/// to delete; tap a manual one to change it (Apple Health ones would be
/// overwritten by the next import, so they can only be deleted).
struct RecentWeighIns: View {
  let session: UserSession
  let rows: [WeighInRow]
  @State private var open = false
  @State private var editing: WeighInRow?
  @State private var error: String?

  var body: some View {
    Section {
      Button {
        Motion.toggle($open)
      } label: {
        HStack {
          Text("Recent weigh-ins").fontWeight(.medium)
          Spacer()
          Chevron(open: open)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .rowPadding(14)
      if open {
        ForEach(rows) { w in
          Button {
            if w.source == "manual" { editing = w }
          } label: {
            HStack {
              Text("\(Format.num(w.kg, 1)) kg").fontWeight(.semibold).monospacedDigit()
              Text((w.measuredAt.map { Format.dateTime($0) } ?? "") + (w.source == "apple_health" ? ", Health" : ""))
                .font(.sm)
                .foregroundStyle(.secondary)
              Spacer()
              // One from Apple Health opens nothing: the next import would overwrite a change.
              if w.source == "manual" { ScreenChevron() }
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityRemoveTraits(w.source == "manual" ? [] : .isButton)
          .swipeButtons([SwipeButton("Delete", tint: .red) { delete(w) }])
        }
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .sheet(item: $editing) { w in EditWeighIn(session: session, row: w) }
  }

  private func delete(_ w: WeighInRow) {
    do {
      try session.deleteWeight(id: w.id)
      error = nil
    } catch {
      self.error = "Couldn't delete on this phone: \(error)"
    }
  }
}

/// Change a manual weigh-in's kg, day or time. Save keeps the stored time
/// as it is when it wasn't changed.
struct EditWeighIn: View {
  let session: UserSession
  let row: WeighInRow
  @Environment(\.dismiss) private var dismiss
  @State private var text: String
  @State private var at: Date
  @State private var error: String?
  /// The saved kg: shown rounded, kept in full while the field shows it.
  @State private var saved: ReadBack

  init(session: UserSession, row: WeighInRow) {
    self.session = session
    self.row = row
    let saved = ReadBack(row.kg)
    _saved = State(initialValue: saved)
    _text = State(initialValue: saved.text)
    _at = State(initialValue: row.measuredAt ?? Date())
  }

  private var kg: Double? { saved.value(text).flatMap { WeighIn.isValid($0) ? $0 : nil } }

  var body: some View {
    SheetScaffold(
      title: "Edit weigh-in", cancel: SheetButton("Cancel") { dismiss() }, confirm: SheetButton("Save", disabled: kg == nil, action: save),
      medium: true
    ) {
      CardList {
        Section {
          HStack {
            TextField("kg", text: $text)
              .keyboardType(.decimalPad)
              .font(.xl2.weight(.semibold))
              .monospacedDigit()
              .accessibilityLabel("Weight in kg")
            Text("kg").foregroundStyle(.secondary)
          }
          DatePicker("Weighed", selection: $at, in: ...Date())
            .environment(\.timeZone, FoodDay.timeZone)
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
    }
    .onChange(of: text) { if !saved.unchanged(text) { saved = ReadBack(nil) } }
  }

  private func save() {
    guard let kg else { return }
    let measuredAt =
      row.measuredAt == at ? row.measuredAtText : at.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    do {
      try session.updateWeight(id: row.id, kg: kg, measuredAt: measuredAt)
      dismiss()
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
    }
  }
}
