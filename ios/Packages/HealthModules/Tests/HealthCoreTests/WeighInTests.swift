import Foundation
import Testing

@testable import HealthCore

/// parseDecimal's cases.
@Suite struct ParseDecimalTests {
  @Test func readsBackTheThousandsSpacesItPrints() {
    #expect(Format.parseDecimal(Format.num(1000, 0)) == 1000)
    #expect(Format.parseDecimal(Format.num(12345.5, 1)) == 12345.5)
    #expect(Format.parseDecimal("1 000,5") == 1000.5)
    #expect(Format.parseDecimal("1\u{00a0}000") == 1000)
    #expect(Format.parseDecimal("1\u{202f}000") == 1000)
  }

  @Test func acceptsDotAndCommaDecimals() {
    #expect(Format.parseDecimal("22.5") == 22.5)
    #expect(Format.parseDecimal("22,5") == 22.5)
    #expect(Format.parseDecimal(" 79,40 ") == 79.4)
    #expect(Format.parseDecimal("80") == 80)
    #expect(Format.parseDecimal(",5") == 0.5)
    #expect(Format.parseDecimal("80,") == 80)
  }

  @Test func rejectsJunkInsteadOfTruncatingIt() {
    for junk in ["", "abc", "1,2,3", "-5", "80 kg", "8 0", "1 00"] {
      #expect(Format.parseDecimal(junk) == nil, "\(junk)")
    }
  }
}

/// Log weight's tap: each case as written in docs/decisions.md (2026-11-24,
/// step 4C), the expected values copied from there.
@Suite struct WeighInTapTests {
  let today = "2026-11-24"
  let earlier = "2026-11-20"
  /// The latest weigh-in: stored 80.64, shown grey as 80.6.
  var older: (kg: Double, day: String?) { (80.64, "2026-11-23") }

  @Test func typedLogsWhatWasTypedOnAnyDay() {
    #expect(WeighIn.tap(typed: "80.2", day: today, today: today, latest: older) == .log(kg: 80.2, fromShown: false))
    #expect(WeighIn.tap(typed: "80.2", day: earlier, today: today, latest: older) == .log(kg: 80.2, fromShown: false))
    #expect(WeighIn.tap(typed: "80.2", day: today, today: today, latest: nil) == .log(kg: 80.2, fromShown: false))
    #expect(WeighIn.tap(typed: "80,2", day: today, today: today, latest: (80.2, today)) == .log(kg: 80.2, fromShown: false))
  }

  @Test func nothingTypedTodayLogsTheGreyNumberShown() {
    #expect(WeighIn.shown(80.64) == "80.6")
    #expect(WeighIn.tap(typed: "", day: today, today: today, latest: older) == .log(kg: 80.6, fromShown: true))
  }

  @Test func nothingTypedOnAnEarlierDayGoesToTheField() {
    #expect(WeighIn.tap(typed: "", day: earlier, today: today, latest: older) == .focusField)
  }

  /// decisions.md 2026-11-25: a second tap the same day logs again.
  @Test func nothingTypedWhenTodayHasAWeighInLogsTheGreyNumberAgain() {
    #expect(WeighIn.tap(typed: "", day: today, today: today, latest: (80.64, today)) == .log(kg: 80.6, fromShown: true))
    #expect(WeighIn.tap(typed: "", day: today, today: today, latest: (80.64, nil)) == .focusField)
  }

  @Test func nothingTypedWithNoWeighInYetGoesToTheField() {
    #expect(WeighIn.tap(typed: "", day: today, today: today, latest: nil) == .focusField)
    #expect(WeighIn.tap(typed: "  ", day: today, today: today, latest: nil) == .focusField)
  }

  @Test func aBadTypedValueIsRefusedAndTheGreyNumberNotUsed() {
    for bad in ["abc", "0", "500", "612", "-5", "80 kg"] {
      #expect(
        WeighIn.tap(typed: bad, day: today, today: today, latest: older) == .reject("Weight must be between 0 and 500 kg"), "\(bad)")
    }
  }
}

@Suite struct WeighInTests {
  @Test func validRange() {
    #expect(WeighIn.isValid(80.4))
    #expect(!WeighIn.isValid(0))
    #expect(!WeighIn.isValid(500))
    #expect(WeighIn.isValid(499.99))
  }

  // Saved as typed (docs/audit-save-failures-plan.md step 3; a third decimal
  // used to be rounded to two): what Log weight logs is the typed number.
  @Test func aThirdDecimalIsKept() {
    #expect(WeighIn.tap(typed: "80.456", day: "2026-11-07", today: "2026-11-07", latest: nil) == .log(kg: 80.456, fromShown: false))
    #expect(WeighIn.tap(typed: "80,125", day: "2026-11-06", today: "2026-11-07", latest: nil) == .log(kg: 80.125, fromShown: false))
  }

  @Test func todayIsNowAndABackfilledDayIsTenUtc() {
    // 8.11.2026 01:30 Helsinki = 7.11. 23:30 UTC: the calendar day is the
    // 8th (not the food day).
    let now = Date(timeIntervalSince1970: 1_794_094_200)
    #expect(FoodDay.dayKey(now) == "2026-11-08")
    #expect(WeighIn.measuredAt(day: "2026-11-08", now: now) == "2026-11-07T23:30:00.000Z")
    #expect(WeighIn.measuredAt(day: "2026-11-05", now: now) == "2026-11-05T10:00:00.000Z")
  }

  // Batch E3: a second weigh-in for a past day is added next to the first.
  @Test func aSecondBackfilledWeighInGetsTheNextFreeMinute() {
    let now = Date(timeIntervalSince1970: 1_794_094_200)
    let at = { (s: String) in Timestamp.parse(s)! }
    #expect(
      WeighIn.measuredAt(day: "2026-11-05", now: now, taken: [at("2026-11-05T10:00:00+00:00")]) == "2026-11-05T10:01:00.000Z")
    #expect(
      WeighIn.measuredAt(
        day: "2026-11-05", now: now, taken: [at("2026-11-05T10:01:00.000Z"), at("2026-11-05T10:00:00.000Z")])
        == "2026-11-05T10:02:00.000Z")
    // Another time of the day (an edited one) leaves 10:00 free.
    #expect(WeighIn.measuredAt(day: "2026-11-05", now: now, taken: [at("2026-11-05T06:30:00Z")]) == "2026-11-05T10:00:00.000Z")
    // Today is now, whatever else today has.
    #expect(WeighIn.measuredAt(day: "2026-11-08", now: now, taken: [now]) == "2026-11-07T23:30:00.000Z")
  }
}
