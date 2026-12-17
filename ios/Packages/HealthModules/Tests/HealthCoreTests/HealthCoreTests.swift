import Foundation
import Testing

@testable import HealthCore

@Suite struct AccentTests {
  @Test func normalizesHex() {
    #expect(Accent.normalizeHex("#E8590C") == "#e8590c")
    #expect(Accent.normalizeHex(" e8590c ") == "#e8590c")
    #expect(Accent.normalizeHex("#e59") == "#ee5599")
    #expect(Accent.normalizeHex("orange") == nil)
    #expect(Accent.normalizeHex("#12345") == nil)
    #expect(Accent.normalizeHex(nil) == nil)
  }

  @Test func whiteLabelOnTheDefaultOrange() {
    #expect(Accent.labelOn(Accent.defaultLight) == Accent.labelLight)
  }

  @Test func darkLabelOnAPaleAccent() {
    #expect(Accent.labelOn("#ffee99") == Accent.labelDark)
  }

  @Test func contrastMatchesWcag() {
    #expect(abs(Accent.contrast("#ffffff", "#000000") - 21) < 1e-9)
    #expect(abs(Accent.contrast("#777777", "#777777") - 1) < 1e-9)
  }
}

@Suite struct FoodDayTests {
  func at(_ iso: String) -> Date { Timestamp.parse(iso)! }

  @Test func rollsOverAtFourInHelsinki() {
    // 03:59 Helsinki (UTC+2 in November) is still the previous food day.
    #expect(FoodDay.foodDayKey(at("2026-11-08T01:59:00Z")) == "2026-11-07")
    #expect(FoodDay.foodDayKey(at("2026-11-08T02:00:00Z")) == "2026-11-08")
  }

  @Test func dstNights() {
    // 29.3.2026: clocks go 03:00 → 04:00 (UTC+2 → +3); 04:00 local = 01:00 UTC.
    #expect(FoodDay.foodDayKey(at("2026-03-29T00:59:00Z")) == "2026-03-28")
    #expect(FoodDay.foodDayKey(at("2026-03-29T01:00:00Z")) == "2026-03-29")
    #expect(FoodDay.start(of: "2026-03-29") == at("2026-03-29T01:00:00Z"))
    // 25.10.2026: clocks go 04:00 → 03:00 (UTC+3 → +2); 04:00 local = 02:00 UTC.
    #expect(FoodDay.foodDayKey(at("2026-10-25T01:30:00Z")) == "2026-10-24")
    #expect(FoodDay.start(of: "2026-10-25") == at("2026-10-25T02:00:00Z"))
    // Winter time (UTC+2): 04:00 local = 02:00 UTC.
    #expect(FoodDay.start(of: "2026-12-06") == at("2026-12-06T02:00:00Z"))
    // `instant` goes through the same conversion: 00:00 and 04:00 on both change days.
    #expect(FoodDay.instant("2026-03-29", 0, 0) == at("2026-03-28T22:00:00Z"))
    #expect(FoodDay.instant("2026-10-25", 0, 0) == at("2026-10-24T21:00:00Z"))
    #expect(FoodDay.instant("2026-10-25", 4, 0) == at("2026-10-25T02:00:00Z"))
  }

  @Test func addsDaysAcrossMonthsAndLeapYears() {
    #expect(FoodDay.addDays("2026-03-31", 1) == "2026-04-01")
    #expect(FoodDay.addDays("2028-03-01", -1) == "2028-02-29")
    #expect(FoodDay.addDays("2026-01-01", -1) == "2025-12-31")
  }
}

@Suite struct FormatTests {
  @Test func finnishNumbersWithAPoint() {
    #expect(Format.num(1234.5, 1) == "1\u{a0}234.5")
    #expect(Format.metric(2345.5) == "2\u{a0}346")
    #expect(Format.num(nil) == "—")
    #expect(Format.kg(82.35) == "82.35")
    #expect(Format.kg(82.3) == "82.3")
    #expect(Format.kg(80) == "80")
  }

  @Test func datesInHelsinki() {
    let now = Timestamp.parse("2026-11-08T12:00:00Z")!
    #expect(Format.shortDate(Timestamp.parse("2026-10-18T05:30:00Z")!, now: now) == "Sun 18.10.")
    #expect(Format.clock(Timestamp.parse("2026-10-18T05:30:00Z")!) == "08:30")
    #expect(Format.dayLabel("2025-12-31", now: now) == "Wed 31.12.2025")
    #expect(Format.duration(seconds: 27_120) == "7 h 32 min")
  }

  @Test func parsesPostgrestTimestamps() {
    #expect(Timestamp.parse("2026-11-08T10:00:00+00:00") == Timestamp.parse("2026-11-08T10:00:00Z"))
    let micro = Timestamp.parse("2026-11-08T10:00:00.123456+00:00")!
    #expect(abs(micro.timeIntervalSince(Timestamp.parse("2026-11-08T10:00:00Z")!) - 0.123) < 0.001)
    #expect(Timestamp.parse("not a time") == nil)
  }
}
