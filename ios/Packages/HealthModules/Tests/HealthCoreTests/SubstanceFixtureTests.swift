// Step 5a's fixed answers (ios/Fixtures/web-logic.json → substances): what
// you had from both logs, the caffeine left and when it's mostly cleared,
// an intake item's content per unit, the caffeine tap's time and nights as
// food-day windows (the DST Sunday 25.10.2026 inside a night out).
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let substances: S
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private func close(_ a: Double?, _ b: Double?) -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let x?, let y?): return abs(x - y) <= 1e-9 * max(1, abs(y))
  default: return false
  }
}

private struct JItem: Decodable {
  let grams: Double
  let unit: String
  let abv: Double?
  let serving: Double?
  let micros_100: [Micro]
}

private struct JFood: Decodable {
  let day: String
  let eatenAt: String?
  let items: [JItem]
  var log: FoodLog {
    FoodLog(
      day: day, eatenAt: eatenAt,
      items: items.map { FoodLog.Item(grams: $0.grams, unit: $0.unit, abv: $0.abv, serving: $0.serving, micros: $0.micros_100) })
  }
}

private struct JIntake: Decodable {
  let substance: String
  let dose: Double
  let content: [Micro]
  let takenAt: String
  let name: String?
  let unit: String?
  var log: IntakeLog { IntakeLog(substance: substance, dose: dose, content: content, takenAt: takenAt, name: name, unit: unit) }
}

private struct JWindow: Decodable {
  let day: String
  let start: Double
  let end: Double?
  var window: NightWindow { NightWindow(day: day, start: start, end: end) }
}

private struct JAlcohol: Decodable {
  let grams, standardDrinks, drinks: Double
  let firstAt, lastAt: String?
  func same(_ a: AlcoholSummary) -> Bool {
    close(a.grams, grams) && close(a.standardDrinks, standardDrinks) && close(a.drinks, drinks) && a.firstAt == firstAt
      && a.lastAt == lastAt
  }
}

private struct JCaffeine: Decodable {
  let mg, fromFood, fromIntake: Double
  func same(_ c: CaffeineSummary) -> Bool { close(c.mg, mg) && close(c.fromFood, fromFood) && close(c.fromIntake, fromIntake) }
}

private struct JUnit: Decodable {
  let name: String
  let unit: String
  let count: Double
}

private struct JNicotine: Decodable {
  let units: Double
  let byUnit: [JUnit]
  let mg: Double?
  let lastAt: String?
  func same(_ n: NicotineSummary) -> Bool {
    close(n.units, units) && close(n.mg, mg) && n.lastAt == lastAt && n.byUnit.count == byUnit.count
      && zip(n.byUnit, byUnit).allSatisfy { $0.name == $1.name && $0.unit == $1.unit && close($0.count, $1.count) }
  }
}

private struct JRange: Decodable {
  let from, to: Double
  let alcohol: JAlcohol
  let caffeine: JCaffeine
  let nicotine: JNicotine
}

private struct JDay: Decodable {
  let alcoholG, caffeineMg, nicotineUnits: Double
}

private struct JDose: Decodable {
  let mg, hoursBefore: Double
}

private struct JCaffeineCase: Decodable {
  let now: Double
  let doses: [JDose]
  let left, left6: Double
  let clearAt, clearAt3: Double?
}

private struct JContent: Decodable {
  let substance, unit, name: String
  let strength: Double?
  let strengthUnit: String?
  let out: [Micro]
  let nutrient: String?
}

private struct S: Decodable {
  let foods: [JFood]
  let intake: [JIntake]
  let windows: [JWindow]
  let ranges: [JRange]
  struct Open: Decodable {
    let alcohol: JAlcohol
    let caffeine: JCaffeine
  }
  let open: Open
  let byDay: [String: JDay]
  let caffeine: [JCaffeineCase]
  struct DayCase: Decodable {
    let at, day: String
  }
  let days: [DayCase]
  let windowsOf: [JWindow]
  struct Boundary: Decodable {
    let day, at: String
  }
  let boundaries: [Boundary]
  struct Tap: Decodable {
    let tap, at: Double
  }
  let taps: [Tap]
  struct Clock: Decodable {
    let hhmm: String
    let now: Double
    let at: Double?
  }
  let clocks: [Clock]
  let contents: [JContent]
  let caffeineContents: [[Micro]]
  let supplementLabel: [Micro]
  struct Kcal: Decodable {
    let abv, carbs, protein, fat, out: Double
  }
  let kcal: [Kcal]
  struct Standard: Decodable {
    let g, out: Double
  }
  let standard: [Standard]
}

private func sameMicros(_ a: [Micro], _ b: [Micro]) -> Bool {
  a.count == b.count && zip(a, b).allSatisfy { $0.key == $1.key && $0.name == $1.name && $0.unit == $1.unit && close($0.amount, $1.amount) }
}

@Suite struct SubstanceFixtureTests {
  fileprivate let s = File.shared.substances
  var foods: [FoodLog] { s.foods.map(\.log) }
  var intake: [IntakeLog] { s.intake.map(\.log) }
  var windows: [NightWindow] { s.windows.map(\.window) }

  @Test func totalsInWindows() {
    for r in s.ranges {
      #expect(r.alcohol.same(Exposures.alcoholIn(foods, from: r.from, to: r.to)), "alcohol \(r.from)")
      #expect(r.caffeine.same(Exposures.caffeineIn(foods, intake, from: r.from, to: r.to)), "caffeine \(r.from)")
      #expect(r.nicotine.same(Exposures.nicotineIn(intake, from: r.from, to: r.to)), "nicotine \(r.from)")
    }
    let from = s.ranges[0].from
    #expect(s.open.alcohol.same(Exposures.alcoholIn(foods, from: from, to: .infinity)))
    #expect(s.open.caffeine.same(Exposures.caffeineIn(foods, intake, from: from, to: .infinity)))
  }

  @Test func perFoodDay() {
    let w = windows
    let out = Exposures.substancesByDay(foods, intake) { NightsOut.foodDayOf($0, w) }
    #expect(Set(out.keys) == Set(s.byDay.keys))
    for (day, d) in s.byDay {
      let o = out[day]!
      #expect(close(o.alcoholG, d.alcoholG) && close(o.caffeineMg, d.caffeineMg) && close(o.nicotineUnits, d.nicotineUnits), "\(day)")
    }
  }

  @Test func caffeineLeftAndCleared() {
    for c in s.caffeine {
      let doses = CaffeineClearance.doses(foods, intake, onset: c.now)
      #expect(doses.count == c.doses.count)
      for (a, b) in zip(doses, c.doses) { #expect(close(a.mg, b.mg) && close(a.hoursBefore, b.hoursBefore)) }
      #expect(close(CaffeineClearance.left(foods, intake, onset: c.now), c.left))
      #expect(close(CaffeineClearance.left(foods, intake, onset: c.now, halfLifeH: 6.2), c.left6))
      #expect(close(CaffeineClearance.clearAt(foods, intake, now: c.now), c.clearAt), "clear \(c.now)")
      #expect(close(CaffeineClearance.clearAt(foods, intake, now: c.now, halfLifeH: 3.1), c.clearAt3))
      // The caffeine-free night level: a higher level clears no later.
      let at = [25.0, 50, 75].map { CaffeineClearance.clearAt(foods, intake, now: c.now, belowMg: $0) }
      #expect(close(at[0], c.clearAt))
      for (lo, hi) in [(at[0], at[1]), (at[1], at[2])] {
        if let lo, let hi { #expect(hi <= lo, "level \(c.now)") }
        if lo == nil { #expect(hi == nil) }
      }
    }
  }

  @Test func nightsAsFoodDays() {
    for d in s.days { #expect(NightsOut.foodDayOf(d.at, windows) == d.day, "\(d.at)") }
    let info = [
      NightInfo(
        row: NightRow(
          id: "a", day: "2026-10-24", startedAt: "2026-10-24T17:00:00.000Z", endedAt: nil, resumedAt: nil, endAt: nil,
          endSource: nil, confirmedAt: nil, noSleep: false), end: NightEnd(at: "2026-10-25T03:40:00.000Z", source: "sleep"),
        logs: [], sleepOnset: nil),
      NightInfo(
        row: NightRow(
          id: "b", day: "2026-11-07", startedAt: "2026-11-07T18:00:00.000Z", endedAt: nil, resumedAt: nil, endAt: nil,
          endSource: nil, confirmedAt: nil, noSleep: false), end: nil, logs: [], sleepOnset: nil),
    ]
    #expect(NightsOut.windows(info) == s.windowsOf.map(\.window))
    for b in s.boundaries { #expect(isoString(ms: NightsOut.boundary(b.day)) == b.at, "\(b.day)") }
    let w = windows
    for t in s.taps {
      #expect(Intake.caffeineLogTime(tapMs: t.tap) { NightsOut.foodDayOf($0, w) } == t.at, "tap \(t.tap)")
    }
    for c in s.clocks { #expect(NightsOut.instantAtClock(c.hhmm, now: c.now) == c.at, "\(c.hhmm) at \(c.now)") }
  }

  @Test func contentPerUnit() {
    for c in s.contents {
      let out = Intake.contentFromStrength(
        substance: c.substance, unit: c.unit, strength: c.strength, strengthUnit: c.strengthUnit, name: c.name)
      #expect(sameMicros(out, c.out), "\(c.substance) \(c.name) \(c.unit)")
      #expect(Intake.nutrientForName(c.name)?.key == c.nutrient, "\(c.name)")
    }
    let b6 = Micros.make("vitamin B6", 2, "mg")!
    let niacin = Micros.make("niacin", 8, "mg")!
    let caf = Micros.make("caffeine", 99, "mg")!
    #expect(sameMicros(Intake.caffeineContent(unit: "can", strength: 80, strengthUnit: "mg", label: [b6, caf, niacin]), s.caffeineContents[0]))
    #expect(sameMicros(Intake.caffeineContent(unit: "mg", strength: nil, strengthUnit: nil), s.caffeineContents[1]))
    let label = [b6, Micros.make("vitamin B6", 1, "mg")!, Micros.make("folate", 200, "µg")!]
    #expect(sameMicros(Intake.supplementContent(name: "B-complex", strength: 1, unit: "mg", label: label), s.supplementLabel))
  }

  @Test func drinkLabels() {
    for k in s.kcal {
      #expect(Alcohol.drinkKcal100(abv: k.abv, carbs: k.carbs, protein: k.protein, fat: k.fat) == k.out, "\(k.abv) \(k.carbs)")
    }
    for x in s.standard { #expect(close(Alcohol.standardDrinks(x.g), x.out)) }
  }
}
