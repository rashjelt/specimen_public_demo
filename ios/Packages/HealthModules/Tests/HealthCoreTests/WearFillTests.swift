// The ring's gaps (2026-11-18): each half hour it was off gets the usual
// activity for that half hour, a logged session's half hours stay as the
// log counts them, today only up to the last sync, and a finished day worn
// under 80 % doesn't teach maintenance.
import Foundation
import HealthCore
import Testing

private let tz = TimeZone(identifier: "Europe/Helsinki")!
private let worn = String(repeating: "1", count: 288)
private let today = "2026-11-18"

/// `classes` with half hours `ks` (from 04:00) not worn.
private func off(_ classes: String, _ ks: Int...) -> String {
  var c = Array(classes)
  for k in ks { for i in k * 6..<k * 6 + 6 { c[i] = "0" } }
  return String(c)
}

private func day(_ d: String, _ classes: String?, kcal: Double = 10, through: String? = nil) -> WearFill.Day {
  WearFill.Day(day: d, classes: classes, nonWearS: nil, kcal: Array(repeating: kcal, count: 48), through: through)
}

private func history(_ n: Int, before d: String, kcal: Double = 10) -> [WearFill.Day] {
  (1...n).map { day(FoodDay.addDays(d, -$0), worn, kcal: kcal) }
}

private func fill(_ days: [WearFill.Day], _ d: String, sessions: [String: [GymSession]] = [:]) -> WearFill.Filled? {
  WearFill.fill(days, sessions: sessions, today: today, timeZone: tz)[d]
}

@Suite struct WearFillTests {
  @Test func aHalfHourOffGetsTheUsualForThatHalfHour() throws {
    let f = try #require(fill(history(5, before: "2026-11-10") + [day("2026-11-10", off(worn, 20), kcal: 0)], "2026-11-10"))
    #expect(f.wear.filledKcal == 10)
    #expect(f.kcal?[20] == 10)
    #expect(f.kcal?[19] == 0)
    #expect(f.wear.minutes == 1440)
    #expect(f.wear.wornMinutes == 1410)
    #expect(!f.wear.tooShort)
  }

  @Test func onlyTheLast28DaysAndFullyWornHalfHoursTeachTheUsual() throws {
    // 27 days at 10 and one at 1000 inside 28 days, older days at 5000, and
    // a day with half hour 20 off at 7000 (not a sample for it).
    var days = (2...28).map { day(FoodDay.addDays("2026-11-10", -$0), worn, kcal: 10) }
    days += (29...40).map { day(FoodDay.addDays("2026-11-10", -$0), worn, kcal: 5000) }
    days.append(day("2026-11-09", off(worn, 20), kcal: 7000))
    days.append(day("2026-11-10", off(worn, 20), kcal: 0))
    let f = try #require(fill(days, "2026-11-10"))
    #expect(abs(f.wear.filledKcal - 10) < 1e-9)
  }

  @Test func underThreeSamplesTakesTheUsualOfAnyHalfHour() throws {
    // Two days with half hour 20 worn (40 kcal everywhere), two with it off (10).
    let days = [
      day("2026-11-06", worn, kcal: 40), day("2026-11-07", worn, kcal: 40),
      day("2026-11-08", off(worn, 20), kcal: 10), day("2026-11-09", off(worn, 20), kcal: 10),
      day("2026-11-10", off(worn, 20), kcal: 0),
    ]
    let f = try #require(fill(days, "2026-11-10"))
    // Half hour 20: 2 samples; any half hour: 96 at 40 and 94 at 10.
    #expect(abs(f.wear.filledKcal - (96 * 40 + 94 * 10) / 190.0) < 1e-9)
  }

  @Test func aLoggedSessionsHalfHoursArentFilled() throws {
    // Half hours 28–29 = 18:00–19:00 in Helsinki; the session 18:00–18:45.
    let s = GymSession(start: "2026-11-10T16:00:00Z", end: "2026-11-10T16:45:00Z")
    let f = try #require(
      fill(history(5, before: "2026-11-10") + [day("2026-11-10", off(worn, 28, 29), kcal: 0)], "2026-11-10",
        sessions: ["2026-11-10": [s]]))
    #expect(abs(f.wear.filledKcal - 5) < 1e-9)  // the half of 18:30–19:00 after it
    #expect(f.kcal?[28] == 0)
  }

  @Test func todayCountsOnlyUpToTheLastSync() throws {
    // Synced 10:00 (half hour 12); Oura's filler after it reads as '0'.
    let c = off(String(repeating: "1", count: 72) + String(repeating: "0", count: 216), 4)
    let f = try #require(
      fill(history(5, before: today) + [day(today, c, kcal: 0, through: "2026-11-18T08:00:00Z")], today))
    #expect(f.wear.minutes == 360)
    #expect(f.wear.wornMinutes == 330)
    #expect(f.wear.filledKcal == 10)
  }

  @Test func noActivityOrZeroOfBothWithoutClassesIsOffAllDay() {
    #expect(WearFill.offAllDay(steps: nil, activeKcal: nil, classes: nil))
    #expect(WearFill.offAllDay(steps: 0, activeKcal: 0, classes: nil))
    #expect(!WearFill.offAllDay(steps: 0, activeKcal: 0, classes: worn))
    #expect(!WearFill.offAllDay(steps: 120, activeKcal: 0, classes: nil))
    let f = fill(history(28, before: "2026-11-10") + [WearFill.offDay("2026-11-10")], "2026-11-10")
    #expect(f?.wear == Wear(wornMinutes: 0, minutes: 1440, filledKcal: 480))
  }

  @Test func onlyDaysBetweenOurasFirstAndNewestAreMissing() {
    let days = ["2026-11-01", "2026-11-03", "2026-11-06"]
    #expect(WearFill.missingDays(days, today: "2026-11-18") == ["2026-11-02", "2026-11-04", "2026-11-05"])
    #expect(WearFill.missingDays(days, today: "2026-11-05") == ["2026-11-02", "2026-11-04"])
    #expect(WearFill.missingDays([], today: "2026-11-18").isEmpty)
  }

  @Test func aDayWornUnder80PercentIsTooShort() {
    #expect(Wear(wornMinutes: 900, minutes: 1440, filledKcal: 0).tooShort)
    #expect(!Wear(wornMinutes: 1152, minutes: 1440, filledKcal: 0).tooShort)
    #expect(
      Wear(wornMinutes: 900, minutes: 1440, filledKcal: 119.6).note
        == "Ring worn 15 h of 24. The other 9 h use your usual activity for those hours (+120 kcal), and this day isn't used for learning.")
  }

  @Test func withoutClassesOurasNonWearSecondsTellTheWear() throws {
    let d = WearFill.Day(day: "2026-11-10", classes: nil, nonWearS: 9 * 3600, kcal: nil)
    let f = try #require(fill([d], "2026-11-10"))
    #expect(f.wear.wornMinutes == 900)
    #expect(f.wear.tooShort)
  }

  @Test func aDayWornUnder80PercentDoesntTeachMaintenance() throws {
    let profile = ProfileBasics(sex: .male, heightCm: 180, birthDate: "1990-01-01")
    var intake: [String: Double] = [:]
    var trend: [TrendPoint] = []
    var plain: [DayActivity] = []
    for i in stride(from: 120, through: 1, by: -1) {
      let d = FoodDay.addDays(today, -i)
      intake[d] = 2600
      trend.append(TrendPoint(date: d, kg: 80, trend: 80))
      plain.append(DayActivity(day: d, source: .oura, steps: 8000, activeKcal: 500, restingKcal: nil, asOf: nil))
    }
    func learn(_ a: [DayActivity]) -> Maintenance? {
      Energy.estimateMaintenance(
        today: today, intakeByDay: intake, trend: trend, activity: a, profile: profile, learnDays: Energy.learnDays,
        digestionFromEaten: true)
    }
    let base = try #require(learn(plain))
    // Every Monday worn 10 h and reading 2 000: left out, so nothing moves.
    let short = plain.map { a -> DayActivity in
      guard FoodDay.weekStart(a.day) == a.day else { return a }
      var b = a
      b.activeKcal = 2000
      b.wear = Wear(wornMinutes: 600, minutes: 1440, filledKcal: 300)
      return b
    }
    let m = try #require(learn(short))
    #expect(abs(m.correction - base.correction) < 1e-6)
    #expect(m.typicalActive?.kcal == base.typicalActive?.kcal)
  }
}
