// Fixed answers (ios/Fixtures/web-logic.json, written by the web app's
// tests before it was removed): every case must come
// out the same here.
import Foundation
import Testing

@testable import HealthCore

private struct Fixtures: Decodable {
  let now: String
  let format: FormatCases
  let weight: WeightCases

  static let shared: Fixtures = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // HealthCoreTests
      .deletingLastPathComponent()  // Tests
      .deletingLastPathComponent()  // HealthModules
      .deletingLastPathComponent()  // Packages
      .deletingLastPathComponent()  // ios
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
  }()
}

private struct N: Decodable { let n: Double; let d: Int?; let out: String }
private struct Instant: Decodable { let iso: String; let out: String }
private struct Day: Decodable { let day: String; let out: String }
private struct Minutes: Decodable { let min: Double; let out: String }
private struct Parse: Decodable { let s: String; let out: Double? }
private struct Units: Decodable {
  struct U: Decodable { let name: String?; let unit: String; let count: Double }
  let byUnit: [U]
  let out: String
}
private struct Dose: Decodable {
  struct E: Decodable { let dose: Double; let strength: Double?; let strength_unit: String? }
  let e: E
  let out: String
}
private struct Caffeine: Decodable {
  let mg: Double
  let clearAt: Double?
  let now: Double
  let tonight: Bool
  let out: String
}

private struct FormatCases: Decodable {
  let num, kg, metric, pct, signed, amount, drinksText: [N]
  let shortDate, clock, dateTime: [Instant]
  let dayLabel, dayMonth: [Day]
  let minutesClock, halfHours, hoursMinutes: [Minutes]
  let parseDecimal: [Parse]
  let unitCounts: [Units]
  let doseText: [Dose]
  let caffeineLine: [Caffeine]
}

private struct WeightCases: Decodable {
  struct Row: Decodable { let measured_at: String; let kg: Double }
  struct On: Decodable { let day: String; let date: String? }
  struct Set: Decodable {
    let name: String
    let rows: [Row]
    let daily: [DailyWeight]
    let points: [TrendPoint]
    let change7: Double?
    let change3: Double?
    let trendOn: [On]
  }
  struct Alpha: Decodable { let alpha: Double; let daily: [DailyWeight]; let points: [TrendPoint] }
  struct Between: Decodable { let a: String; let b: String; let out: Int }
  let sets: [Set]
  let alpha: [Alpha]
  let daysBetween: [Between]
}

private let F = Fixtures.shared
private let now = Timestamp.parse(F.now)!
private func ms(_ v: Double) -> Date { Date(timeIntervalSince1970: v / 1000) }

/// Within rounding of the fixture's double (V8's pow may differ in the last bit).
private func close(_ a: Double?, _ b: Double?) -> Bool {
  switch (a, b) {
  case (nil, nil): true
  case (let a?, let b?): abs(a - b) <= 1e-9 * max(1, abs(b))
  default: false
  }
}

@Suite struct FormatFixtureTests {
  @Test func numbers() {
    for c in F.format.num { #expect(Format.num(c.n, c.d!) == c.out, "num(\(c.n), \(c.d!))") }
    for c in F.format.kg { #expect(Format.kg(c.n) == c.out, "kg(\(c.n))") }
    for c in F.format.metric { #expect(Format.metric(c.n) == c.out, "metric(\(c.n))") }
    for c in F.format.pct { #expect(Format.pct(c.n) == c.out, "pct(\(c.n))") }
    for c in F.format.signed { #expect(Format.signed(c.n, c.d!) == c.out, "signed(\(c.n), \(c.d!))") }
    for c in F.format.amount { #expect(Format.amount(c.n) == c.out, "amount(\(c.n))") }
    for c in F.format.drinksText { #expect(Format.drinksText(c.n) == c.out, "drinksText(\(c.n))") }
  }

  @Test func datesInHelsinki() {
    for c in F.format.shortDate { #expect(Format.shortDate(Timestamp.parse(c.iso)!, now: now) == c.out, "\(c.iso)") }
    for c in F.format.clock { #expect(Format.clock(Timestamp.parse(c.iso)!) == c.out, "\(c.iso)") }
    for c in F.format.dateTime { #expect(Format.dateTime(Timestamp.parse(c.iso)!, now: now) == c.out, "\(c.iso)") }
    for c in F.format.dayLabel { #expect(Format.dayLabel(c.day, now: now) == c.out, "\(c.day)") }
    for c in F.format.dayMonth { #expect(Format.dayMonth(c.day) == c.out, "\(c.day)") }
  }

  @Test func minutes() {
    for c in F.format.minutesClock { #expect(Format.minutesClock(c.min) == c.out, "minutesClock(\(c.min))") }
    for c in F.format.halfHours { #expect(Format.halfHours(c.min) == c.out, "halfHours(\(c.min))") }
    for c in F.format.hoursMinutes { #expect(Format.hoursMinutes(c.min) == c.out, "hoursMinutes(\(c.min))") }
  }

  @Test func parsing() {
    for c in F.format.parseDecimal { #expect(Format.parseDecimal(c.s) == c.out, "parseDecimal(\(c.s.debugDescription))") }
  }

  @Test func lines() {
    for c in F.format.unitCounts {
      let units = c.byUnit.map { Format.UnitCount(name: $0.name, unit: $0.unit, count: $0.count) }
      #expect(Format.unitCounts(units) == c.out)
    }
    for c in F.format.doseText {
      #expect(Format.doseText(dose: c.e.dose, strength: c.e.strength, strengthUnit: c.e.strength_unit) == c.out)
    }
    for c in F.format.caffeineLine {
      #expect(
        Format.caffeineLine(mg: c.mg, clearAt: c.clearAt.map(ms), now: ms(c.now), tonight: c.tonight) == c.out,
        "caffeineLine(\(c.mg))")
    }
  }
}

@Suite struct WeightFixtureTests {
  @Test func trendsMatchTheWeb() {
    for s in F.weight.sets {
      let rows = s.rows.map { (measuredAt: Timestamp.parse($0.measured_at)!, kg: $0.kg) }
      #expect(WeightTrend.dailyWeights(rows) == s.daily, "\(s.name) daily")
      let points = WeightTrend.points(rows)
      #expect(points.map(\.date) == s.points.map(\.date), "\(s.name) dates")
      for (p, w) in zip(points, s.points) {
        #expect(p.kg == w.kg)
        #expect(close(p.trend, w.trend), "\(s.name) \(p.date): \(p.trend) vs \(w.trend)")
      }
      #expect(close(WeightTrend.change(points, days: 7), s.change7), "\(s.name) change7")
      #expect(close(WeightTrend.change(points, days: 3), s.change3), "\(s.name) change3")
      for o in s.trendOn { #expect(WeightTrend.on(points, o.day)?.date == o.date, "\(s.name) on \(o.day)") }
    }
  }

  @Test func otherAlphas() {
    for c in F.weight.alpha {
      let points = WeightTrend.ewma(c.daily, alpha: c.alpha)
      #expect(points.count == c.points.count)
      for (p, w) in zip(points, c.points) { #expect(close(p.trend, w.trend), "alpha \(c.alpha) \(p.date)") }
    }
  }

  @Test func daysBetween() {
    for c in F.weight.daysBetween { #expect(WeightTrend.daysBetween(c.a, c.b) == c.out, "\(c.a) → \(c.b)") }
  }
}
