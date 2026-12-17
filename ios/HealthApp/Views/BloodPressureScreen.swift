// Body's Blood pressure (own screens step 6, 2026-11-26): a row on Body,
// only while Settings → Body → Track blood pressure is on, and this screen.
// It opened in place until then, 1 009 pt (1 483 with Recent readings)
// against a 742 pt page, and a List runs an opening that tall too fast
// (docs/own-screens-plan.md). The parts: BloodPressureViews.swift.
import HealthCore
import HealthData
import SwiftUI
import UIKit

/// The latest reading and the averages, the entry, the chart, then the
/// recent readings, last.
struct BloodPressureScreen: View {
  let session: UserSession
  @State private var home: BloodPressureHome

  /// `first`: Body's copy, drawn as the screen slides in.
  init(session: UserSession, first: BloodPressureHome) {
    self.session = session
    _home = State(initialValue: first)
  }

  var body: some View {
    CardList {
      BloodPressureSummary(home: home)
      BloodPressureEntry(session: session, recentNotes: home.recentNotes)
      if !home.readings.isEmpty { BloodPressureChart(readings: home.readings) }
      if !home.readings.isEmpty { RecentReadings(session: session, rows: Array(home.readings.prefix(10))) }
    }
    .inlineTitle("Blood pressure")
    // A pushed screen has a top bar, so iOS shows its keyboard bar; the
    // tab's own pill (KeypadExit) is for a tab, which has none.
    .toolbar {
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
      }
    }
    .task {
      // Tracking switched off keeps the last copy: Body drops the row. A stop
      // keeps Body's copy on screen and only logs (answer 1a).
      _ = await ReadoutFeed.run(session.readouts.body(), name: "bloodPressure", hadValue: true) { value in
        if let bp = value.bloodPressure { home = bp }
      }
    }
  }
}

/// "128/82 mmHg", its pulse, time and note, then one row per window: the
/// averages over 30 days, 90 days and a year (home readings come in series,
/// not daily), split into morning and evening as the home protocol measures.
private struct BloodPressureSummary: View {
  let home: BloodPressureHome

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        if let latest = home.readings.first {
          (Text("\(latest.systolic)/\(latest.diastolic)").font(.xl4.weight(.bold))
            + Text(" mmHg").font(.xl.weight(.semibold)).foregroundStyle(.secondary))
            .monospacedDigit()
          Text(([latest.pulse.map { "Pulse \($0) bpm" }, Format.dateTime(latest.measuredAt)].compactMap { $0 }).joined(separator: ", "))
            .font(.sm).foregroundStyle(.secondary).monospacedDigit()
          if let note = latest.note { Text(note).font(.sm).foregroundStyle(.secondary) }
        } else {
          Text("No readings yet — log your first below.").foregroundStyle(.secondary)
        }
      }
      .rowPadding(16)
      ForEach(BloodPressure.windows(home.readings.map(\.reading), now: Date()), id: \.days) { w in
        VStack(alignment: .leading, spacing: 2) {
          LabeledContent(BloodPressure.windowLabel(w.days)) {
            Text(Self.line(w.all)).monospacedDigit()
          }
          if let m = w.morning, let e = w.evening {
            Text("Morning \(Self.short(m)), Evening \(Self.short(e))")
              .font(.xs).foregroundStyle(.secondary).monospacedDigit()
          }
        }
        .rowPadding(12)
      }
    }
  }

  /// "124/80, pulse 62 bpm (12)".
  private static func line(_ a: BloodPressure.Average) -> String {
    BloodPressure.pair(a.systolic, a.diastolic) + (a.pulse.map { ", pulse \(Format.num($0, 0)) bpm" } ?? "") + " (\(a.count))"
  }

  /// "126/81 (6)".
  private static func short(_ a: BloodPressure.Average) -> String {
    "\(BloodPressure.pair(a.systolic, a.diastolic)) (\(a.count))"
  }
}
