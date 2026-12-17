// Batch C: blood pressure limits (refused, never rounded or clamped),
// morning and evening, and the 30-day, 90-day and year averages.
import Foundation
import Testing

@testable import HealthCore

private func at(_ iso: String) -> Date { Timestamp.parse(iso)! }

private func reading(_ iso: String, _ sys: Int, _ dia: Int, _ pulse: Int? = nil) -> BloodPressure.Reading {
  BloodPressure.Reading(measuredAt: at(iso), systolic: sys, diastolic: dia, pulse: pulse)
}

@Suite struct BloodPressureTests {
  private func refusal(_ sys: String, _ dia: String, _ pulse: String = "", _ note: String = "") -> String? {
    if case .failure(let r) = BloodPressure.parse(systolic: sys, diastolic: dia, pulse: pulse, note: note) { return r.message }
    return nil
  }

  @Test func keepsAReadingAsTyped() throws {
    let typed = try BloodPressure.parse(systolic: " 128", diastolic: "82 ", pulse: "61", note: "  fasted, no stimulants ").get()
    #expect(typed == BloodPressure.Typed(systolic: 128, diastolic: 82, pulse: 61, note: "fasted, no stimulants"))
    let bare = try BloodPressure.parse(systolic: "300", diastolic: "200", pulse: " ", note: " ").get()
    #expect(bare.pulse == nil && bare.note == nil)
    #expect((try? BloodPressure.parse(systolic: "50", diastolic: "30", pulse: "20", note: "").get()) != nil)
    #expect((try? BloodPressure.parse(systolic: "51", diastolic: "30", pulse: "250", note: "").get()) != nil)
  }

  @Test func refusesWhatIsOutsideTheLimits() {
    #expect(refusal("49", "30") == "Systolic must be 50–300 mmHg")
    #expect(refusal("301", "80") == "Systolic must be 50–300 mmHg")
    #expect(refusal("120", "29") == "Diastolic must be 30–200 mmHg")
    #expect(refusal("250", "201") == "Diastolic must be 30–200 mmHg")
    #expect(refusal("120", "80", "19") == "Pulse must be 20–250 bpm")
    #expect(refusal("120", "80", "251") == "Pulse must be 20–250 bpm")
    #expect(refusal("80", "80") == "Systolic must be higher than diastolic")
    #expect(refusal("120", "130") == "Systolic must be higher than diastolic")
    #expect(refusal("", "80") == "Systolic is missing")
    #expect(refusal("120", "") == "Diastolic is missing")
    #expect(refusal("120", "80", "", String(repeating: "x", count: 201)) == "Note: at most 200 characters")
  }

  @Test func refusesADecimalInsteadOfRoundingIt() {
    #expect(refusal("120,5", "80") == "Systolic must be a whole number")
    #expect(refusal("120", "80.4") == "Diastolic must be a whole number")
    #expect(refusal("120", "80", "61.5") == "Pulse must be a whole number")
    #expect(refusal("12a", "80") == "Systolic must be 50–300 mmHg")
    #expect(refusal("-120", "80") == "Systolic must be 50–300 mmHg")
  }

  @Test func morningAndEveningInHelsinki() {
    // 2026-11-11 is UTC+2 in Helsinki.
    #expect(BloodPressure.period(at("2026-11-11T02:00:00Z")) == .morning)  // 04:00
    #expect(BloodPressure.period(at("2026-11-11T09:59:00Z")) == .morning)  // 11:59
    #expect(BloodPressure.period(at("2026-11-11T10:00:00Z")) == nil)  // 12:00
    #expect(BloodPressure.period(at("2026-11-11T14:59:00Z")) == nil)  // 16:59
    #expect(BloodPressure.period(at("2026-11-11T15:00:00Z")) == .evening)  // 17:00
    #expect(BloodPressure.period(at("2026-11-11T01:59:00Z")) == .evening)  // 03:59
  }

  @Test func averagesOverThirtyNinetyDaysAndAYear() throws {
    let now = at("2026-11-11T18:00:00Z")
    let readings = [
      reading("2026-11-11T06:40:00Z", 130, 84, 60),  // morning
      reading("2026-11-11T06:41:00Z", 126, 80),  // morning, no pulse
      reading("2026-11-10T17:00:00Z", 120, 78, 64),  // evening
      reading("2026-11-10T11:00:00Z", 124, 82, 62),  // 13:00: neither
      reading("2026-09-01T06:00:00Z", 140, 90, 70),  // within 90 days
      reading("2025-11-01T06:00:00Z", 150, 95),  // more than a year ago
    ]
    let windows = BloodPressure.windows(readings, now: now)
    #expect(windows.map(\.days) == [30, 90])  // the year adds nothing to 90 days: not shown twice
    let month = windows[0]
    #expect(month.all == BloodPressure.Average(systolic: 125, diastolic: 81, pulse: 62, count: 4))
    #expect(month.morning == BloodPressure.Average(systolic: 128, diastolic: 82, pulse: 60, count: 2))
    #expect(month.evening == BloodPressure.Average(systolic: 120, diastolic: 78, pulse: 64, count: 1))
    #expect(windows[1].all.count == 5)
    #expect(windows[1].all.systolic == 128)
    #expect(BloodPressure.windowLabel(30) == "Last 30 days")
    #expect(BloodPressure.windowLabel(365) == "Last year")
    #expect(BloodPressure.pair(124.5, 80.4) == "125/80")
  }

  @Test func noReadingsNoWindows() {
    #expect(BloodPressure.windows([], now: Date()).isEmpty)
    #expect(BloodPressure.average([]) == nil)
    // Only old ones: none in the last 30 days, the 90 days start the list.
    let old = [reading("2026-09-01T06:00:00Z", 140, 90)]
    #expect(BloodPressure.windows(old, now: at("2026-11-11T18:00:00Z")).map(\.days) == [90])
  }
}
