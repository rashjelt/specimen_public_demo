// Step 4a's fixed answers (ios/Fixtures/web-logic.json → food): meal times
// and months, the day/week/month math and the
// micronutrients.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let food: FoodCases

  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private struct FoodCases: Decodable {
  let calendar: CalendarCases
  let nutrition: NutritionCases
  let micros: MicroCases
}

private struct IsoOut: Decodable { let iso: String; let out: String }
private struct CalendarCases: Decodable {
  struct Minutes: Decodable { let iso: String; let out: Double }
  struct InDay: Decodable { let day: String; let iso: String; let out: Bool }
  struct Zoned: Decodable { let day: String; let time: String; let out: String }
  struct Week: Decodable { let day: String; let out: Int }
  struct Months: Decodable { let day: String; let n: Int; let out: String }
  struct DayOut: Decodable { let day: String; let out: String }
  struct MealTime: Decodable { let now: String; let openEnd: Bool; let out: String }
  struct Shift: Decodable { let iso: String; let d: Double; let day: String; let openEnd: Bool; let out: String }
  let round: [IsoOut]
  let minutes: [Minutes]
  let inDay: [InDay]
  let zoned: [Zoned]
  let isoWeek: [Week]
  let addMonths: [Months]
  let monthEnd: [DayOut]
  let mealTimes: [MealTime]
  let shifts: [Shift]
}

private struct JMacros: Decodable {
  let kcal, protein, carbs, fat: Double
  let fiber: Double?
  var macros: Macros { Macros(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber) }
}

private struct JEntry: Decodable {
  struct Item: Decodable { let grams: Double; let per100: JMacros }
  let day: String
  let eatenAt: String?
  let items: [Item]
  let notMeal: Bool?
  let alcoholG: Double?
  var entry: EntryLike {
    let m = items.map { i in
      EntryLike.Item(
        grams: i.grams,
        per100: Per100(kcal: i.per100.kcal, protein: i.per100.protein, carbs: i.per100.carbs, fat: i.per100.fat, fiber: i.per100.fiber))
    }
    return EntryLike(day: day, eatenAt: eatenAt, items: m, notMeal: notMeal ?? false, alcoholG: alcoholG ?? 0)
  }
}

private struct JWindow: Decodable { let firstMin, lastMin, windowMin: Double }
private struct JDay: Decodable {
  let day: String
  let totals: JMacros
  let entryCount: Int
  let window: JWindow?
  let logged, hasMeal, fasted: Bool
  let alcoholG: Double
}

private struct JRange: Decodable {
  struct D: Decodable { let day: String; let totals: JMacros?; let target: Double? }
  let from, to: String
  let days: [D]
  let daysLogged: Int
  let totalKcal: Double
  let avgKcal, avgProtein, avgCarbs, avgFat, avgFiber, rangeTarget, avgFirstMin, avgLastMin, avgWindowMin: Double?
  let weekStart: String?
  let week: Int?
  let weeklyTarget: Double?
  let remainingKcal: Double?
}

private struct NutritionCases: Decodable {
  struct Span: Decodable { let day: String; let goal: String; let out: JRange }
  struct Fasting: Decodable { let day: String; let can: Bool; let question: Double? }
  struct Mark: Decodable { let day: String; let status: String }
  struct Kind: Decodable {
    struct I: Decodable { let abv: Double?; let substance: String? }
    let items: [I]
    let nonMeal: Bool
    let kind: String?
  }
  struct Threshold: Decodable { let kg: Double; let out: Double }
  let entries: [JEntry]
  let fasted: [String]
  let days: [String: JDay]
  let weeks: [Span]
  let months: [Span]
  let fasting: [Fasting]
  let marks: [Mark]
  let byTime: [String]
  let kinds: [Kind]
  let threshold: [Threshold]
  let lastMeal: String?
}

private struct JMicro: Decodable {
  let key, name, unit: String
  let amount: Double
  var micro: Micro { Micro(key: key, name: name, unit: unit, amount: amount) }
}

private struct MicroCases: Decodable {
  struct Make: Decodable {
    let name: String
    let amount: Double
    let unit: String
    let out: JMicro?
  }
  struct InOut: Decodable { let `in`: [JMicro]; let out: [JMicro] }
  struct Parsed: Decodable {
    let text: String
    let macros: [String: Double]
    let macroLines: [String]
    let micros: [JMicro]
    let skipped: [String]
    let twice: [String]
  }
  struct Fill: Decodable { let lists: [[JMicro]]; let out: [[JMicro]] }
  struct Named: Decodable { let name: String; let micros: [JMicro] }
  struct Sources: Decodable { let foods: [Named]; let others: [Named] }
  struct SourceOut: Decodable {
    struct S: Decodable { let name: String; let amount: Double; let share: Double }
    let key, name, unit: String
    let amount: Double
    let sources: [S]
  }
  struct Group: Decodable { let key, name, out: String }
  struct Covered: Decodable { let list: [JMicro]; let out: Bool }
  struct Intake: Decodable {
    struct E: Decodable { let substance: String; let dose: Double; let content: [JMicro] }
    let entries: [E]
    let out: [JMicro]
  }
  let make: [Make]
  let canonical: InOut
  let merged: [JMicro]
  let parsed: [Parsed]
  let fill: Fill
  let sources: Sources
  let sourcesOut: [SourceOut]
  let groups: [Group]
  let covered: [Covered]
  let intake: Intake
}

private func close(_ a: Double?, _ b: Double?) -> Bool {
  switch (a, b) {
  case (nil, nil): true
  case (let a?, let b?): abs(a - b) <= 1e-9 * max(1, abs(b))
  default: false
  }
}

private func same(_ a: Macros?, _ b: JMacros?) -> Bool {
  switch (a, b) {
  case (nil, nil): true
  case (let a?, let b?):
    close(a.kcal, b.kcal) && close(a.protein, b.protein) && close(a.carbs, b.carbs) && close(a.fat, b.fat)
      && close(a.fiber, b.fiber)
  default: false
  }
}

private func same(_ a: [Micro], _ b: [JMicro]) -> Bool {
  a.count == b.count
    && zip(a, b).allSatisfy { $0.key == $1.key && $0.name == $1.name && $0.unit == $1.unit && close($0.amount, $1.amount) }
}

private func iso(_ ms: Double) -> String { isoString(ms: ms) }

@Suite struct FoodCalendarFixtures {
  fileprivate let c = File.shared.food.calendar

  @Test func halfHoursAndMinutes() {
    for x in c.round { #expect(iso(FoodDay.roundToHalfHour(ms: parseMs(x.iso)!)) == x.out, "\(x.iso)") }
    for x in c.minutes { #expect(FoodDay.foodDayMinutes(x.iso) == x.out, "\(x.iso)") }
  }

  @Test func mealDayAndZones() {
    for x in c.inDay { #expect(FoodDay.inMealDay(x.day, x.iso) == x.out, "\(x.day) \(x.iso)") }
    for x in c.zoned {
      let hm = x.time.split(separator: ":").compactMap { Int($0) }
      #expect(iso(FoodDay.zonedToUtcMs(x.day, hm[0], hm[1])) == x.out, "\(x.day) \(x.time)")
    }
  }

  @Test func weeksAndMonths() {
    for x in c.isoWeek { #expect(FoodDay.isoWeek(x.day) == x.out, "\(x.day)") }
    for x in c.addMonths { #expect(FoodDay.addMonths(x.day, x.n) == x.out, "\(x.day) \(x.n)") }
    for x in c.monthEnd { #expect(FoodDay.monthEnd(x.day) == x.out, "\(x.day)") }
  }

  @Test func mealTimes() {
    for x in c.mealTimes {
      #expect(iso(FoodDay.defaultMealTime(nowMs: parseMs(x.now)!, openEnd: x.openEnd)) == x.out, "\(x.now) \(x.openEnd)")
    }
    for x in c.shifts {
      let out = FoodDay.shiftMealTime(ms: parseMs(x.iso)!, deltaMin: x.d, foodDay: x.day, openEnd: x.openEnd)
      #expect(iso(out) == x.out, "\(x.iso) \(x.d) \(x.openEnd)")
    }
  }
}

@Suite struct NutritionFixtures {
  fileprivate let n = File.shared.food.nutrition

  var days: [String: DaySummary] { Nutrition.summarizeDays(n.entries.map(\.entry), fasted: Set(n.fasted)) }

  static func goal(_ name: String) -> (String) -> Double? {
    switch name {
    case "partial": { d in d == "2026-10-23" ? nil : 2000 + Double((Int(d.suffix(2)) ?? 0) % 7) * 37.5 }
    case "full": { d in 2100.5 + Double(Int(d.suffix(2)) ?? 0) }
    default: { _ in nil }
    }
  }

  @Test func daySummaries() {
    let d = days
    #expect(Set(d.keys) == Set(n.days.keys))
    for (key, want) in n.days {
      guard let got = d[key] else { continue }
      #expect(same(got.totals, want.totals), "\(key)")
      #expect(got.entryCount == want.entryCount && got.logged == want.logged && got.hasMeal == want.hasMeal, "\(key)")
      #expect(got.fasted == want.fasted && close(got.alcoholG, want.alcoholG), "\(key)")
      #expect(close(got.window?.firstMin, want.window?.firstMin) && close(got.window?.windowMin, want.window?.windowMin), "\(key)")
      #expect(close(got.window?.lastMin, want.window?.lastMin), "\(key)")
    }
  }

  private func check(_ r: RangeSummary, _ want: JRange, _ label: String) {
    #expect(r.from == want.from && r.to == want.to && r.daysLogged == want.daysLogged, "\(label)")
    #expect(close(r.totalKcal, want.totalKcal) && close(r.avgKcal, want.avgKcal), "\(label)")
    #expect(close(r.avgProtein, want.avgProtein) && close(r.avgCarbs, want.avgCarbs) && close(r.avgFat, want.avgFat), "\(label)")
    #expect(close(r.avgFiber, want.avgFiber) && close(r.rangeTarget, want.rangeTarget), "\(label)")
    #expect(close(r.avgFirstMin, want.avgFirstMin) && close(r.avgLastMin, want.avgLastMin), "\(label)")
    #expect(close(r.avgWindowMin, want.avgWindowMin), "\(label)")
    #expect(r.days.count == want.days.count, "\(label)")
    for (a, b) in zip(r.days, want.days) {
      #expect(a.day == b.day && same(a.totals, b.totals) && close(a.target, b.target), "\(label) \(a.day)")
    }
  }

  @Test func weeksAndMonths() {
    let d = days
    for w in n.weeks {
      let got = Nutrition.summarizeWeek(d, w.day, goal: Self.goal(w.goal))
      check(got.range, w.out, "week \(w.day)")
      #expect(got.weekStart == w.out.weekStart && got.week == w.out.week, "\(w.day)")
      #expect(close(got.weeklyTarget, w.out.weeklyTarget) && close(got.remainingKcal, w.out.remainingKcal), "\(w.day)")
    }
    for m in n.months { check(Nutrition.summarizeMonth(d, m.day, goal: Self.goal(m.goal)), m.out, "month \(m.day)") }
  }

  @Test func fastingOrderAndKinds() {
    let d = days
    let marks = n.marks.map { FoodDayMarkRow(day: $0.day, status: FoodDayMark(rawValue: $0.status)!) }
    for f in n.fasting {
      #expect(Nutrition.canBeFasting(d[f.day]) == f.can, "\(f.day)")
      #expect(close(Nutrition.fastingQuestion(d, marks, f.day), f.question), "\(f.day)")
    }
    let rows: [(id: String, eaten: String?, created: String)] = [
      ("a", "2026-11-08T10:00:00Z", "2026-11-08T09:00:00Z"), ("b", nil, "2026-11-08T08:00:00Z"),
      ("c", "2026-11-08T18:00:00Z", "2026-11-08T07:00:00Z"), ("d", nil, "2026-11-08T11:00:00Z"),
      ("e", "2026-11-08T10:00:00Z", "2026-11-08T12:00:00Z"), ("f", "2026-11-08T10:00:00.000Z", "2026-11-08T12:00:00Z"),
    ]
    #expect(Nutrition.byTimeEaten(rows, eatenAt: { $0.eaten }, createdAt: { $0.created }).map(\.id) == n.byTime)
    for k in n.kinds {
      let items = k.items.map { MealTagItem(abv: $0.abv, substance: $0.substance) }
      #expect(Nutrition.isNonMealEntry(items) == k.nonMeal && Nutrition.nonMealKind(items) == k.kind)
    }
    for t in n.threshold { #expect(Nutrition.proteinMealThreshold(t.kg) == t.out, "\(t.kg)") }
    #expect(
      Nutrition.lastMealAt(["2026-11-08T20:00:00Z", nil, "2026-11-08T23:30:00Z", "2026-11-08T05:00:00Z"], day: "2026-11-08")
        == n.lastMeal)
  }
}

@Suite struct MicroFixtures {
  fileprivate let m = File.shared.food.micros

  @Test func makeAndCanonical() {
    for x in m.make {
      let got = Micros.make(x.name, x.amount, x.unit)
      #expect(same(got.map { [$0] } ?? [], x.out.map { [$0] } ?? []), "\(x.name) \(x.amount) \(x.unit) → \(String(describing: got))")
    }
    #expect(same(Micros.canonical(m.canonical.in.map(\.micro)), m.canonical.out))
    #expect(same(Micros.merge(m.canonical.in.map(\.micro)), m.merged))
  }

  @Test func pastedLabels() {
    for p in m.parsed {
      let r = Micros.parseLabelText(p.text)
      #expect(Dictionary(uniqueKeysWithValues: r.macros.map { ($0.key.rawValue, $0.value) }) == p.macros, "\(p.text)")
      #expect(r.macroLines == p.macroLines, "\(p.text)")
      #expect(same(r.micros, p.micros), "\(p.text): \(r.micros)")
      #expect(r.skipped == p.skipped, "\(p.text): \(r.skipped)")
      #expect(r.twice == p.twice, "\(p.text): \(r.twice)")
    }
  }

  @Test func combinedAndSources() {
    let out = Micros.fillCombined(m.fill.lists.map { $0.map(\.micro) })
    #expect(out.count == m.fill.out.count)
    for (a, b) in zip(out, m.fill.out) { #expect(same(a, b)) }
    let got = Micros.sources(
      m.sources.foods.map { (name: $0.name, micros: $0.micros.map(\.micro)) },
      others: m.sources.others.map { (name: $0.name, micros: $0.micros.map(\.micro)) })
    #expect(got.count == m.sourcesOut.count)
    for (a, b) in zip(got, m.sourcesOut) {
      #expect(a.micro.key == b.key && a.micro.name == b.name && close(a.micro.amount, b.amount))
      #expect(a.sources.count == b.sources.count, "\(b.key)")
      for (s, t) in zip(a.sources, b.sources) {
        #expect(s.name == t.name && close(s.amount, t.amount) && close(s.share, t.share), "\(b.key) \(s.name)")
      }
    }
  }

  @Test func groupsCoverageIntake() {
    for g in m.groups { #expect(Micros.group(key: g.key, name: g.name).rawValue == g.out, "\(g.name)") }
    for c in m.covered { #expect(Micros.hasMicronutrients(c.list.map(\.micro)) == c.out) }
    let got = Micros.intakeMicros(m.intake.entries.map { (substance: $0.substance, dose: $0.dose, content: $0.content.map(\.micro)) })
    #expect(same(got, m.intake.out))
  }
}
