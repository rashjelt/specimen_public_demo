// Blood pressure's parts (batch C, 2026-11-11), laid out on their own
// screen (BloodPressureScreen.swift, own screens step 6): the entry with a
// note on the situation; a chart of systolic, diastolic and pulse; the
// recent readings (swipe to delete, tap to edit). Limits and averages:
// HealthCore's BloodPressure.
import Charts
import HealthCore
import HealthData
import SwiftUI

/// Systolic / diastolic mmHg and pulse bpm, as whole numbers.
private struct ReadingFields: View {
  @Binding var systolic: String
  @Binding var diastolic: String
  @Binding var pulse: String

  var body: some View {
    HStack(spacing: 6) {
      field("Sys", $systolic, "Systolic in mmHg")
      Text("/").foregroundStyle(.secondary)
      field("Dia", $diastolic, "Diastolic in mmHg")
      Text("mmHg").font(.sm).foregroundStyle(.secondary)
      Spacer(minLength: 8)
      field("Pulse", $pulse, "Pulse in bpm, optional")
      Text("bpm").font(.sm).foregroundStyle(.secondary)
    }
  }

  private func field(_ placeholder: String, _ text: Binding<String>, _ label: String) -> some View {
    TextField(placeholder, text: text)
      .keyboardType(.numberPad)
      .font(.xl.weight(.semibold))
      .monospacedDigit()
      .multilineTextAlignment(.center)
      .frame(width: 64)
      .padding(.vertical, 10)
      .chipBackground(radius: 12)
      .accessibilityLabel(label)
  }
}

/// The note on the situation, with the last notes to tap.
private struct NoteField: View {
  @Binding var note: String
  let recent: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("Note, e.g. fasted, no stimulants", text: $note)
        .accessibilityLabel("Note")
      if !recent.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(recent, id: \.self) { n in
              Button(n) { note = n }
                .font(.sm)
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .chipBackground(radius: 10)
            }
          }
        }
      }
    }
  }
}

/// The entry: the reading, when it was measured (now by default), a note,
/// Log. The note stays after Log, for the second reading of a sitting.
struct BloodPressureEntry: View {
  let session: UserSession
  let recentNotes: [String]
  @State private var systolic = ""
  @State private var diastolic = ""
  @State private var pulse = ""
  @State private var note = ""
  /// nil = now (`NowDatePicker`).
  @State private var at: Date?
  @State private var error: String?
  @State private var howOpen = false

  var body: some View {
    Section {
      ReadingFields(systolic: $systolic, diastolic: $diastolic, pulse: $pulse)
        .rowPadding(top: 16, bottom: 8)
      NowDatePicker(picked: $at, components: [.date, .hourAndMinute]) { Text("Measured").foregroundStyle(.secondary) }
        .font(.sm)
      NoteField(note: $note, recent: recentNotes)
      Button("Log", action: log)
        .buttonStyle(.accentFill)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .disabled(systolic.isEmpty || diastolic.isEmpty)
      if let error { Text(error).foregroundStyle(.red) }
      // One row that grows in place.
      VStack(alignment: .leading, spacing: 8) {
        Button {
          // No animation: it opens inside this row (Motion.appear).
          howOpen.toggle()
        } label: {
          HStack {
            Text("How to measure").fontWeight(.medium)
            Spacer()
            Chevron(open: howOpen)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("bp.how")
        if howOpen { Text(Self.how).font(.sm).foregroundStyle(.secondary).transition(Motion.appear) }
      }
    }
  }

  /// The home protocol (Sharman 2016, Australian Family Physician; the ESH's).
  static let how = """
    Sit for 5 minutes first, back supported, feet flat, legs uncrossed, the cuff on a bare upper arm at heart level. \
    Measure before food and medication, at least 30 minutes after caffeine or smoking, with an empty bladder, \
    without talking. Take 2 readings 1 minute apart and log both. Measure in the morning and in the evening, \
    at about the same times and in the same situation; a note says what was different. For a check, 7 days in a row \
    (at least 5); doctors leave out the first day.
    """

  private func log() {
    switch BloodPressure.parse(systolic: systolic, diastolic: diastolic, pulse: pulse, note: note) {
    case .failure(let r):
      error = r.message
    case .success(let t):
      do {
        try session.write {
          try $0.addBloodPressure(
            systolic: t.systolic, diastolic: t.diastolic, pulse: t.pulse, note: t.note, measuredAt: Timestamp.iso(at ?? Date()))
        }
        systolic = ""
        diastolic = ""
        pulse = ""
        at = nil
        error = nil
      } catch {
        self.error = "Couldn't save on this phone: \(error)"
      }
    }
  }
}

/// Systolic and diastolic in the accent colour (diastolic lighter), pulse in
/// grey, over 1M · 3M · 1Y · All (1Y first: readings come in series).
struct BloodPressureChart: View {
  let readings: [BloodPressureRow]
  @State private var range: WeightTrend.Range = .year
  @State private var selected: Date?

  private var shown: [BloodPressureRow] {
    guard let days = range.days else { return readings }
    let from = Date().addingTimeInterval(-Double(days) * 86_400)
    return readings.filter { $0.measuredAt > from }
  }

  var body: some View {
    Section {
      WebSegmented(selection: $range, options: WeightTrend.Range.allCases.map { ($0, $0.rawValue) }, inCard: true)
        .listRowSeparator(.hidden)
      let data = shown.reversed() as [BloodPressureRow]
      if data.count < 2 {
        Text("Log a few readings to see the chart.")
          .font(.sm).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 20)
      } else {
        chart(data).frame(height: 220)
        HStack(spacing: 14) {
          legend("Systolic", AnyShapeStyle(.tint))
          legend("Diastolic", AnyShapeStyle(.tint.opacity(0.5)))
          legend("Pulse", AnyShapeStyle(Color.secondary))
        }
        .font(.xs)
        .listRowSeparator(.hidden)
      }
    }
  }

  private func legend(_ name: String, _ style: AnyShapeStyle) -> some View {
    HStack(spacing: 4) {
      Circle().fill(style).frame(width: 8, height: 8)
      Text(name).foregroundStyle(.secondary)
    }
  }

  private func chart(_ data: [BloodPressureRow]) -> some View {
    let lo = data.map { min($0.diastolic, $0.pulse ?? $0.diastolic) }.min()!
    let hi = data.map(\.systolic).max()!
    let pick = selected.flatMap { s in data.min { abs($0.measuredAt.timeIntervalSince(s)) < abs($1.measuredAt.timeIntervalSince(s)) } }
    return Chart {
      ForEach(data) { r in
        LineMark(x: .value("Time", r.measuredAt), y: .value("mmHg", r.systolic), series: .value("Series", "Systolic"))
          .foregroundStyle(.tint)
          .symbol(.circle)
          .symbolSize(20)
        LineMark(x: .value("Time", r.measuredAt), y: .value("mmHg", r.diastolic), series: .value("Series", "Diastolic"))
          .foregroundStyle(.tint.opacity(0.5))
          .symbol(.circle)
          .symbolSize(20)
      }
      ForEach(data.filter { $0.pulse != nil }) { r in
        LineMark(x: .value("Time", r.measuredAt), y: .value("bpm", r.pulse!), series: .value("Series", "Pulse"))
          .foregroundStyle(Color.secondary)
          .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
          .symbol(.circle)
          .symbolSize(14)
      }
      if let pick {
        RuleMark(x: .value("Time", pick.measuredAt))
          .foregroundStyle(Color(.separator))
          .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
            VStack(alignment: .leading, spacing: 2) {
              Text(Format.dateTime(pick.measuredAt)).fontWeight(.medium)
              Text("\(pick.systolic)/\(pick.diastolic) mmHg").foregroundStyle(.tint)
              if let p = pick.pulse { Text("Pulse \(p) bpm").foregroundStyle(.secondary) }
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
    .chartYScale(domain: max(0, lo - 10)...(hi + 10))
    .chartYAxis {
      AxisMarks(position: .leading) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
        AxisValueLabel { if let v = value.as(Double.self) { Text(Format.num(v, 0)) } }
      }
    }
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 4)) { value in
        AxisValueLabel { if let d = value.as(Date.self) { Text(Format.dayMonth(FoodDay.dayKey(d))) } }
      }
    }
    .chartXSelection(value: $selected)
    // A new range shows at once: animating every mark to it lagged (2026-11-21).
    .transaction(value: range) { $0.animation = nil }
  }
}

/// The last ten readings under a plain heading, always shown (5a, own
/// screens step 6). Swipe left to delete, tap to change.
struct RecentReadings: View {
  let session: UserSession
  let rows: [BloodPressureRow]
  @State private var editing: BloodPressureRow?
  @State private var error: String?

  var body: some View {
    Section(heading: "Recent readings") {
      ForEach(rows) { r in
        Button {
          editing = r
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              HStack {
                Text("\(r.systolic)/\(r.diastolic)").fontWeight(.semibold).monospacedDigit()
                Text(([r.pulse.map { "pulse \($0) bpm" }, Format.dateTime(r.measuredAt)].compactMap { $0 }).joined(separator: ", "))
                  .font(.sm).foregroundStyle(.secondary).monospacedDigit()
              }
              if let note = r.note { Text(note).font(.xs).foregroundStyle(.secondary) }
            }
            Spacer()
            ScreenChevron()
          }
          .foregroundStyle(Color.primary)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeButtons([SwipeButton("Delete", tint: .red) { delete(r) }])
      }
      if let error { Text(error).foregroundStyle(.red) }
    }
    .sheet(item: $editing) { r in EditReading(session: session, row: r) }
  }

  private func delete(_ r: BloodPressureRow) {
    do {
      try session.write { try $0.deleteBloodPressure(id: r.id) }
      error = nil
    } catch {
      self.error = "Couldn't delete on this phone: \(error)"
    }
  }
}

/// Change a reading's values, time or note. Save keeps the stored time as
/// it is when it wasn't changed.
private struct EditReading: View {
  let session: UserSession
  let row: BloodPressureRow
  @Environment(\.dismiss) private var dismiss
  @State private var systolic: String
  @State private var diastolic: String
  @State private var pulse: String
  @State private var note: String
  @State private var at: Date
  @State private var error: String?

  init(session: UserSession, row: BloodPressureRow) {
    self.session = session
    self.row = row
    _systolic = State(initialValue: String(row.systolic))
    _diastolic = State(initialValue: String(row.diastolic))
    _pulse = State(initialValue: row.pulse.map(String.init) ?? "")
    _note = State(initialValue: row.note ?? "")
    _at = State(initialValue: row.measuredAt)
  }

  var body: some View {
    SheetScaffold(
      title: "Edit reading", cancel: SheetButton("Cancel") { dismiss() },
      confirm: SheetButton("Save", disabled: systolic.isEmpty || diastolic.isEmpty, action: save), medium: true
    ) {
      CardList {
        Section {
          ReadingFields(systolic: $systolic, diastolic: $diastolic, pulse: $pulse)
          DatePicker("Measured", selection: $at, in: ...Date())
            .environment(\.timeZone, FoodDay.timeZone)
          NoteField(note: $note, recent: [])
        }
        if let error { Text(error).foregroundStyle(.red) }
      }
    }
  }

  private func save() {
    switch BloodPressure.parse(systolic: systolic, diastolic: diastolic, pulse: pulse, note: note) {
    case .failure(let r):
      error = r.message
    case .success(let t):
      let measuredAt = row.measuredAt == at ? row.measuredAtText : Timestamp.iso(at)
      do {
        try session.write {
          try $0.updateBloodPressure(
            id: row.id, systolic: t.systolic, diastolic: t.diastolic, pulse: t.pulse, note: t.note, measuredAt: measuredAt)
        }
        dismiss()
      } catch {
        self.error = "Couldn't save on this phone: \(error)"
      }
    }
  }
}
