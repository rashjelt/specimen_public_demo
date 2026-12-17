// Step 5c's fixed answers (ios/Fixtures/web-logic.json → night): BAC, sleep
// units (a night out ended by sleep, one without a sleep, one waiting, a
// marked night at home, Watch nights), each unit's logs and what you had,
// sleep outcomes vs your normal with HRV recovery, the next day vs your
// usual days, the next gym session vs its trend, Today's morning unit and
// Recent nights.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let night: N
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

private struct JMark: Decodable { let alcoholG, drinks, nicotine: Double }

private struct JNight: Decodable {
  let day: String
  let source: String
  let bedtimeStart, bedtimeEnd, onset: String?
  let asleepS, hrv, sleepScore, readiness, lowestHr, avgHr, latencyMin, efficiency, deepS, remS: Double?
  let mark: JMark?
  var night: Night {
    Night(
      day: day, source: Device(rawValue: source)!, bedtimeStart: bedtimeStart, bedtimeEnd: bedtimeEnd, onset: onset,
      asleepS: asleepS, hrv: hrv, sleepScore: sleepScore, readiness: readiness, lowestHr: lowestHr, avgHr: avgHr,
      latencyMin: latencyMin, efficiency: efficiency, deepS: deepS, remS: remS,
      mark: mark.map { NightMark(alcoholG: $0.alcoholG, drinks: $0.drinks, nicotine: $0.nicotine) })
  }
}

private struct JEnd: Decodable { let at, source: String }

private struct JNightOut: Decodable {
  let id, day, startedAt: String
  let end: JEnd?
  let noSleep: Bool
  var info: NightInfo {
    NightInfo(
      row: NightRow(
        id: id, day: day, startedAt: startedAt, endedAt: nil, resumedAt: nil, endAt: nil, endSource: nil, confirmedAt: nil,
        noSleep: noSleep), end: end.map { NightEnd(at: $0.at, source: $0.source) }, logs: [], sleepOnset: nil)
  }
}

private struct JItem: Decodable {
  let grams: Double
  let unit: String
  let abv, serving: Double?
  let micros_100: [Micro]
  let food_id: String?
  let name: String
  let substance: String?
}

private struct JFood: Decodable {
  let day: String
  let eatenAt: String?
  let items: [JItem]
  var log: FoodLog {
    FoodLog(
      day: day, eatenAt: eatenAt,
      items: items.map {
        FoodLog.Item(
          grams: $0.grams, unit: $0.unit, abv: $0.abv, serving: $0.serving, micros: $0.micros_100, foodId: $0.food_id,
          name: $0.name, substance: $0.substance)
      })
  }
}

private struct JIntake: Decodable {
  let substance: String
  let dose: Double
  let content: [Micro]
  let takenAt: String
  let name, unit: String?
  let strength: Double?
  let strengthUnit: String?
  var log: IntakeLog {
    IntakeLog(
      substance: substance, dose: dose, content: content, takenAt: takenAt, name: name, unit: unit, strength: strength,
      strengthUnit: strengthUnit)
  }
}

private struct JUnit: Decodable {
  let day: String
  let sleepDay, sleepSource: String?
  let nightsOut: [String]
  let onset, from: Double?
  let to: Double
  let noSleep, waiting: Bool
  func same(_ u: SleepUnit) -> Bool {
    u.day == day && u.sleep?.day == sleepDay && u.sleep?.source.rawValue == sleepSource
      && u.nightsOut.map(\.row.id) == nightsOut && u.onset == onset && (u.from.isFinite ? u.from : nil) == from
      && u.to == to && u.noSleep == noSleep && u.waiting == waiting
  }
}

private struct JForDay: Decodable {
  let day: String
  let unit: JUnit?
}

private struct JAlcohol: Decodable {
  let grams, drinks, standardDrinks, avgAbv, spiritsShare, durationMin, paceGPerHour: Double
  let start, lastAt: String
  let lastToSleepMin, bac: Double?
  func same(_ a: AlcoholInputs) -> Bool {
    close(a.grams, grams) && close(a.drinks, drinks) && close(a.standardDrinks, standardDrinks) && close(a.avgAbv, avgAbv)
      && close(a.spiritsShare, spiritsShare) && close(a.durationMin, durationMin) && close(a.paceGPerHour, paceGPerHour)
      && a.start == start && a.lastAt == lastAt && close(a.lastToSleepMin, lastToSleepMin) && close(a.bac, bac)
  }
}

private struct JUnitCount: Decodable {
  let name: String?
  let unit: String
  let count: Double
}

private struct JNicotine: Decodable {
  let units: Double
  let byUnit: [JUnitCount]
  let mg: Double?
  let lastAt: String
  let lastToSleepMin: Double?
  func same(_ n: NicotineInputs) -> Bool {
    close(n.units, units) && close(n.mg, mg) && n.lastAt == lastAt && close(n.lastToSleepMin, lastToSleepMin)
      && n.byUnit.count == byUnit.count
      && zip(n.byUnit, byUnit).allSatisfy { $0.name == $1.name && $0.unit == $1.unit && close($0.count, $1.count) }
  }
}

private struct JDose: Decodable { let mg, hoursBefore: Double }

private struct JCaffeine: Decodable {
  let mg, after15Mg: Double
  let leftAtOnsetMg: Double?
  let doses: [JDose]
  func same(_ c: CaffeineInputs) -> Bool {
    close(c.mg, mg) && close(c.after15Mg, after15Mg) && close(c.leftAtOnsetMg, leftAtOnsetMg) && c.doses.count == doses.count
      && zip(c.doses, doses).allSatisfy { close($0.mg, $1.mg) && close($0.hoursBefore, $1.hoursBefore) }
  }
}

private struct JStrength: Decodable {
  let amount: Double
  let unit: String
}

private struct JTaken: Decodable {
  let key, name, lastAt: String
  let doses: Double
  let strength: JStrength?
  let lastToSleepMin: Double?
  func same(_ t: TakenSupplement) -> Bool {
    t.key == key && t.name == name && t.lastAt == lastAt && close(t.doses, doses) && t.strength?.amount == strength?.amount
      && t.strength?.unit == strength?.unit && close(t.lastToSleepMin, lastToSleepMin)
  }
}

private struct JInputs: Decodable {
  let alcohol: JAlcohol?
  let nicotine: JNicotine?
  let caffeine: JCaffeine?
  let items: [JTaken]
  func same(_ i: NightInputs) -> Bool {
    (alcohol == nil) == (i.alcohol == nil) && (alcohol.map { $0.same(i.alcohol!) } ?? true)
      && (nicotine == nil) == (i.nicotine == nil) && (nicotine.map { $0.same(i.nicotine!) } ?? true)
      && (caffeine == nil) == (i.caffeine == nil) && (caffeine.map { $0.same(i.caffeine!) } ?? true)
      && items.count == i.items.count && zip(items, i.items).allSatisfy { $0.same($1) }
  }
}

private struct JInputCase: Decodable {
  let unit: Int
  let foods, intake: [Int]
  let withBody: Bool
  let out: JInputs
}

private struct JVs: Decodable {
  let value, normal, diff: Double
  let sds: Double?
  let n: Int
  static func same(_ a: VsNormal?, _ b: JVs?) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    return close(a.value, b.value) && close(a.normal, b.normal) && close(a.diff, b.diff) && close(a.sds, b.sds) && a.n == b.n
  }
}

private struct JRecovery: Decodable {
  let kind: String
  let nights: Int?
  var recovery: Recovery {
    switch kind {
    case "within": .within
    case "back": .back(nights!)
    case "interrupted": .interrupted(nights!)
    case "not_yet": .notYet(nights!)
    default: .notBack(nights!)
    }
  }
}

private struct JOutcomes: Decodable {
  let source: String
  let baselineNights: Int
  let hrv, lowestHr, avgHr, latencyMin, efficiency, deepMin, deepPct, remMin, remPct, readiness: JVs?
  let recovery: JRecovery?
  func same(_ o: SleepOutcomes) -> Bool {
    o.source.rawValue == source && o.baselineNights == baselineNights && JVs.same(o.hrv, hrv)
      && JVs.same(o.lowestHr, lowestHr) && JVs.same(o.avgHr, avgHr) && JVs.same(o.latencyMin, latencyMin)
      && JVs.same(o.efficiency, efficiency) && JVs.same(o.deepMin, deepMin) && JVs.same(o.deepPct, deepPct)
      && JVs.same(o.remMin, remMin) && JVs.same(o.remPct, remPct) && JVs.same(o.readiness, readiness)
      && o.recovery == recovery?.recovery
  }
}

private struct JOutcomeCase: Decodable {
  let unit: Int
  let today: String?
  let out: JOutcomes
}

private struct JMorning: Decodable {
  let today, foodToday: String
  let day, sleepDay: String?
}

private struct JRecent: Decodable { let day, detail: String }

private struct JDayItem: Decodable {
  let abv: Double?
  let substance: String?
  let kcal_100g, grams: Double
}

private struct JDayFood: Decodable {
  let day: String
  let items: [JDayItem]
  var food: DayFood {
    DayFood(day: day, items: items.map { .init(abv: $0.abv, substance: $0.substance, kcal100: $0.kcal_100g, grams: $0.grams) })
  }
}

private struct JUsual: Decodable {
  let day: String
  let steps, food: JVs?
}

private struct JSet: Decodable {
  let date, exerciseId: String
  let reps, weightKg: Double
  let isWarmup: Bool
  let rir: Double?
  var set: DeloadSet { DeloadSet(date: date, exerciseId: exerciseId, reps: reps, weightKg: weightKg, isWarmup: isWarmup, rir: rir) }
}

private struct JSession: Decodable {
  let at: String
  let exercises: Int
  let medianPct: Double
}

private struct JSessionCase: Decodable {
  let onset: Double
  let out: JSession?
}

private struct JBacDrink: Decodable { let at, grams: Double }
private struct JBody: Decodable {
  let sex: String
  let weightKg: Double
}
private struct JBac: Decodable {
  let drinks: [JBacDrink]
  let body: JBody
  let at: Double
  let out: Double?
}

private struct JKey: Decodable { let name, out: String }

private struct N: Decodable {
  let nights: [JNight]
  let nightsOut: [JNightOut]
  let foods: [JFood]
  let intake: [JIntake]
  let today: String
  let units: [JUnit]
  let forDay: [JForDay]
  let inputs: [JInputCase]
  let outcomes, outcomesEarly: [JOutcomeCase]
  let unusual: [String]
  let morning: [JMorning]
  let recent: [JRecent]
  let steps: [String: Double]
  let dayFoods: [JDayFood]
  let kcal: [String: Double]
  let usual: [JUsual]
  let sets: [JSet]
  let sessions: [JSessionCase]
  let bac: [JBac]
  let keys: [JKey]
  let doseNights: [JDoseNightsCase]
}

private struct JDoseNightsCase: Decodable {
  let since, foodToday: String
  let out: [JDoseNight]
}

private let n = File.shared.night
private let nights = n.nights.map(\.night)
private let nightsOut = n.nightsOut.map(\.info)
private let foods = n.foods.map(\.log)
private let intake = n.intake.map(\.log)
private let units = NightSummaries.sleepUnits(nights, nightsOut)

struct NightFixtureTests {
  @Test func doseNights() {
    #expect(n.doseNights.count == 2)
    for c in n.doseNights {
      let out = DoseNights.build(
        nights: nights, nightsOut: nightsOut, steps: n.steps, kcal: n.kcal, foods: foods, intake: intake, since: c.since,
        today: n.today, foodToday: c.foodToday)
      #expect(out.count == c.out.count, "\(c.since)")
      for (a, b) in zip(out, c.out) { #expect(b.same(a), "\(c.since) \(a.day)") }
    }
  }

  @Test func bloodAlcohol() {
    #expect(n.bac.count == 25)
    for c in n.bac {
      let out = Bac.at(
        c.drinks.map { Bac.Drink(at: $0.at, grams: $0.grams) }, c.at,
        body: Bac.Body(sex: Sex(rawValue: c.body.sex)!, weightKg: c.body.weightKg),
        absorbMinutes: 30)  // the web app's value, which the fixed fixture was made with
      #expect(close(out, c.out), "\(c.at) \(c.body.weightKg)")
    }
    for k in n.keys { #expect(NightSummaries.supplementKey(k.name) == k.out) }
  }

  @Test func sleepUnitsAndDays() {
    #expect(units.count == n.units.count)
    for (u, j) in zip(units, n.units) { #expect(j.same(u), "\(j.day)") }
    for c in n.forDay {
      let u = NightSummaries.unitForDay(units, c.day)
      #expect((u == nil) == (c.unit == nil) && (c.unit.map { $0.same(u!) } ?? true), "\(c.day)")
    }
    #expect(NightSummaries.unusualDays(units).sorted() == n.unusual)
    for c in n.morning {
      let u = NightSummaries.morningUnit(units, today: c.today, foodToday: c.foodToday)
      #expect(u?.day == c.day && u?.sleep?.day == c.sleepDay, "\(c.today)")
    }
    let recent = NightSummaries.recent(units, fromDay: "2026-10-09")
    #expect(recent.map(\.day) == n.recent.map(\.day))
    #expect(recent.map { NightSummaries.recentDetail($0) } == n.recent.map(\.detail))
  }

  @Test func whatYouHad() {
    let male = Bac.Body(sex: .male, weightKg: 80)
    #expect(n.inputs.count == units.count)
    for c in n.inputs {
      let u = units[c.unit]
      let own = NightSummaries.unitLogs(u, nightsOut, foods: foods, intake: intake)
      let foodIdx = own.foods.map { f in foods.firstIndex(of: f)! }
      let intakeIdx = own.intake.map { e in intake.firstIndex(of: e)! }
      #expect(foodIdx == c.foods && intakeIdx == c.intake, "unit \(c.unit)")
      let out = NightSummaries.nightInputs(
        unit: u, foods: own.foods, intake: own.intake, allFoods: foods, allIntake: intake, body: c.withBody ? male : nil,
        servings: ["fo": 2])
      #expect(c.out.same(out), "unit \(c.unit) \(u.day)")
    }
  }

  @Test func sleepVsNormal() {
    for c in n.outcomes + n.outcomesEarly {
      let out = NightOutcomes.sleepOutcomes(units[c.unit].sleep!, nights, today: c.today ?? n.today)
      #expect(c.out.same(out), "unit \(c.unit) \(units[c.unit].day) \(c.today ?? n.today)")
    }
  }

  @Test func nextDayAndGym() {
    let kcal = NightOutcomes.foodKcalByDay(n.dayFoods.map(\.food))
    #expect(kcal.keys.sorted() == n.kcal.keys.sorted())
    for (d, v) in n.kcal { #expect(close(kcal[d], v), "\(d)") }
    let unusual = NightSummaries.unusualDays(units)
    for c in n.usual {
      #expect(JVs.same(NightOutcomes.vsUsualDays(c.day, n.steps, unusual), c.steps), "steps \(c.day)")
      #expect(JVs.same(NightOutcomes.vsUsualDays(c.day, kcal, unusual), c.food), "food \(c.day)")
    }
    let sets = n.sets.map(\.set)
    for c in n.sessions {
      let out = NightOutcomes.nextSessionVsTrend(sets, onset: c.onset)
      #expect(out?.at == c.out?.at && out?.exercises == c.out?.exercises && close(out?.medianPct, c.out?.medianPct), "\(c.onset)")
    }
  }
}
