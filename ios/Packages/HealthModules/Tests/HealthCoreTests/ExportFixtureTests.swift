// Step 8c's fixed answers (ios/Fixtures/web-logic.json → export): the export's
// JSON and its three CSVs, character for character, for a week with every
// kind of log, one meal (Copy this meal as JSON), an empty month and a day
// whose meal order needs V8's sort; plus toPrecision(4) and the
// preset ranges.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let export: E
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private struct E: Decodable {
  struct M: Decodable {
    let key, name, unit: String
    let amount: Double
    var micro: Micro { Micro(key: key, name: name, unit: unit, amount: amount) }
  }
  struct P: Decodable {
    let kcal, protein, carbs, fat: Double
    let fiber: Double?
  }
  struct Item: Decodable {
    let name: String
    let grams: Double
    let unit: String
    let per100: P
    let micros: [M]
    let abv: Double?
    let substance: String?
    let serving: Double?
  }
  struct Entry: Decodable {
    let day, name: String
    let eatenAt: String?
    let createdAt: String
    let fromSavedMeal: Bool
    let routine: String?
    let items: [Item]
  }
  struct Oura: Decodable {
    let day: String
    let steps, activeKcal, activityScore, sleepScore, readiness, hrvAvg, lowestHr, totalSleepS, deepS, remS, efficiency: Double?
    let bedtimeStart, bedtimeEnd: String?
  }
  struct Intake: Decodable {
    let takenAt, substance, name: String
    let dose: Double
    let unit: String
    let strength: Double?
    let strengthUnit: String?
    let content: [M]
    let routine: String?
  }
  struct NightOut: Decodable {
    let day, startedAt: String
    let endedAt, endSource: String?
    let noSleep: Bool
  }
  struct Alcohol: Decodable {
    let grams, drinks, standardDrinks, avgAbv, spiritsShare: Double
    let start, lastAt: String
    let durationMin, paceGPerHour: Double
    let lastToSleepMin, bac: Double?
  }
  struct Nicotine: Decodable {
    let units: Double
    let mg: Double?
    let lastAt: String
    let lastToSleepMin: Double?
  }
  struct Caffeine: Decodable {
    let mg, after15Mg: Double
    let leftAtOnsetMg: Double?
  }
  struct Strength: Decodable {
    let amount: Double
    let unit: String
  }
  struct Taken: Decodable {
    let key, name: String
    let doses: Double
    let strength: Strength?
    let lastAt: String
    let lastToSleepMin: Double?
  }
  struct Inputs: Decodable {
    let alcohol: Alcohol?
    let nicotine: Nicotine?
    let caffeine: Caffeine?
    let items: [Taken]
  }
  struct After: Decodable {
    let marked: Bool
    let sleepOnset: String?
    let inputs: Inputs
  }
  struct Mark: Decodable { let day, status: String }
  struct Targets: Decodable {
    let dailyKcal, weeklyKcal, dailyProteinG: Double?
    let deficitKcal: Double
  }
  struct Csv: Decodable { let ingredient, meal, day: String }
  struct Case: Decodable {
    let name, from, to, generatedAt: String
    let targets: Targets
    let entries: [Entry]
    let oura: [Oura]?
    let intake: [Intake]?
    let nightsOut: [NightOut]?
    let nightInputs: [String: After]?
    let foodDayMarks: [Mark]?
    let daysLogged: Int
    let avgKcal: Double
    let json: String
    let csv: Csv
  }
  struct Sig: Decodable { let x, out: Double }
  struct Preset: Decodable { let today, preset, from, to: String }
  let cases: [Case]
  let sig: [Sig]
  let presets: [Preset]
}

private func build(_ c: E.Case) -> ExportDoc {
  let entries = c.entries.map { e in
    ExportEntry(
      day: e.day, name: e.name, eatenAt: e.eatenAt, createdAt: e.createdAt, fromSavedMeal: e.fromSavedMeal, routine: e.routine,
      items: e.items.map { i in
        ExportItem(
          name: i.name, grams: i.grams, unit: i.unit,
          per100: Per100(kcal: i.per100.kcal, protein: i.per100.protein, carbs: i.per100.carbs, fat: i.per100.fat, fiber: i.per100.fiber),
          micros100: i.micros.map(\.micro), abv: i.abv, substance: i.substance, serving: i.serving)
      })
  }
  var input = ExportInput(
    from: c.from, to: c.to,
    targets: ExportTargets(
      dailyKcal: c.targets.dailyKcal, weeklyKcal: c.targets.weeklyKcal, dailyProteinG: c.targets.dailyProteinG,
      deficitKcal: c.targets.deficitKcal))
  input.generatedAt = Timestamp.parse(c.generatedAt)!
  input.oura = (c.oura ?? []).map { o in
    var x = ExportOura(day: o.day)
    (x.steps, x.activeKcal, x.activityScore, x.sleepScore, x.readiness) = (o.steps, o.activeKcal, o.activityScore, o.sleepScore, o.readiness)
    (x.hrvAvg, x.lowestHr, x.totalSleepS, x.deepS, x.remS, x.efficiency) = (o.hrvAvg, o.lowestHr, o.totalSleepS, o.deepS, o.remS, o.efficiency)
    (x.bedtimeStart, x.bedtimeEnd) = (o.bedtimeStart, o.bedtimeEnd)
    return x
  }
  input.intake = c.intake?.map { e in
    ExportIntakeEntry(
      takenAt: e.takenAt, substance: e.substance, name: e.name, dose: e.dose, unit: e.unit, strength: e.strength,
      strengthUnit: e.strengthUnit, content: e.content.map(\.micro), routine: e.routine)
  }
  input.nightsOut = c.nightsOut?.map {
    ExportNightOutInput(day: $0.day, startedAt: $0.startedAt, endedAt: $0.endedAt, endSource: $0.endSource, noSleep: $0.noSleep)
  }
  input.nightInputs = (c.nightInputs ?? [:]).mapValues { n in
    let i = n.inputs
    return ExportNightAfter(
      marked: n.marked, sleepOnset: n.sleepOnset,
      inputs: NightInputs(
        alcohol: i.alcohol.map { a in
          AlcoholInputs(
            grams: a.grams, drinks: a.drinks, standardDrinks: a.standardDrinks, avgAbv: a.avgAbv, spiritsShare: a.spiritsShare, start: a.start,
            lastAt: a.lastAt, durationMin: a.durationMin, paceGPerHour: a.paceGPerHour, lastToSleepMin: a.lastToSleepMin, bac: a.bac)
        },
        nicotine: i.nicotine.map { NicotineInputs(units: $0.units, byUnit: [], mg: $0.mg, lastAt: $0.lastAt, lastToSleepMin: $0.lastToSleepMin) },
        caffeine: i.caffeine.map { CaffeineInputs(mg: $0.mg, after15Mg: $0.after15Mg, leftAtOnsetMg: $0.leftAtOnsetMg, doses: []) },
        items: i.items.map { t in
          TakenSupplement(
            key: t.key, name: t.name, doses: t.doses, strength: t.strength.map { ($0.amount, $0.unit) }, lastAt: t.lastAt,
            lastToSleepMin: t.lastToSleepMin)
        }))
  }
  input.foodDayMarks = (c.foodDayMarks ?? []).map { FoodDayMarkRow(day: $0.day, status: FoodDayMark(rawValue: $0.status)!) }
  return Export.build(entries, input)
}

@Suite struct ExportFixtureTests {
  /// The Watch's nights and days aren't read since 2026-11-21, after the
  /// web: the note says Oura only, the week's one Watch day (5 Nov) takes
  /// Oura's row for it (4000 steps, no kcal or score), and the Watch's
  /// night after 4 Nov goes, as Oura has no sleep that night.
  static func ouraOnly(_ json: String) -> String {
    var out = json.replacingOccurrences(
      of:
        "activity = that day's activity from one device (the Apple Watch when it has the day, else Oura, whose activity day also runs 04:00–04:00); night_after = sleep for the night following the food day from one device (Oura first, else the Apple Watch; both date a night by its wake-up day),",
      with:
        "activity = that day's activity from Oura, whose activity day also runs 04:00–04:00; night_after = Oura's sleep for the night following the food day, dated by its wake-up day,"
    )
    .replacing(
      /("activity": \{\n *)"source": "apple_watch",(\n *)"steps": 10234,(\n *)"active_kcal": 500.4,/
    ) { m in "\(m.1)\"source\": \"oura\",\(m.2)\"steps\": 4000,\(m.3)\"active_kcal\": null," }
    // A Watch night: the whole night_after object and the comma before it.
    while let head = out.firstMatch(of: /,\n *"night_after": \{\n *"wake_day": "[^"]+",\n *"source": "apple_watch"/) {
      var depth = 0
      var end = head.range.lowerBound
      for i in out[head.range.lowerBound...].indices {
        if out[i] == "{" { depth += 1 }
        if out[i] == "}" {
          depth -= 1
          if depth == 0 {
            end = out.index(after: i)
            break
          }
        }
      }
      out.removeSubrange(head.range.lowerBound..<end)
    }
    return out
  }

  @Test func jsonAndCsvMatchTheWeb() {
    for c in File.shared.export.cases {
      let doc = build(c)
      // The marked note gained supplements that affect sleep (2026-11-21) and
      // the late doses rules (2026-11-25), after the web.
      // Alcohol during sleep (2026-11-21), after the web: the note, and two
      // fields after the BAC (null, as the fixture's nights have no load).
      let json = c.json.replacingOccurrences(
        of: "before sleep onset or nicotine in the 6 h before; such nights are left out of the HRV baselines.",
        with:
          "before sleep onset, nicotine within its product's hours before (6 h by default), caffeine left at sleep onset at the caffeine night level or more, or an item set to affect sleep (a stimulant or a sleep aid) taken late; such nights are left out of the normals unless that substance was late on more than 1 in 4 of the 60 nights with recorded sleep before."
      )
      .replacingOccurrences(
        of: "for comparing nights only.",
        with:
          "for comparing nights only; est_alcohol_during_sleep_permille_h is the same curve's area over the first 6 h of sleep, and est_hours_asleep_with_alcohol the hours at 0.05 ‰ or more in them (both at 0.15 ‰ an hour)."
      )
      // The half-life in use, named (2026-12-06); the fixture's is the 4 h default.
      .replacingOccurrences(
        of: "caffeine_left_at_sleep_onset_mg uses a 4 h half-life over",
        with: "caffeine_left_at_sleep_onset_mg uses your caffeine half-life, 4 h (Settings → Substances), over"
      )
      .replacing(/( *)("est_bac_at_sleep_onset_permille": [^,\n]+,\n)/) { m in
        "\(m.1)\(m.2)\(m.1)\"est_alcohol_during_sleep_permille_h\": null,\n\(m.1)\"est_hours_asleep_with_alcohol\": null,\n"
      }
      #expect(Export.json(doc) == Self.ouraOnly(json), "\(c.name): JSON")
      #expect(Export.csv(doc, .ingredient) == c.csv.ingredient, "\(c.name): CSV per ingredient")
      #expect(Export.csv(doc, .meal) == c.csv.meal, "\(c.name): CSV per meal")
      #expect(Export.csv(doc, .day) == c.csv.day, "\(c.name): CSV per day")
      #expect(doc.daysLogged == c.daysLogged && doc.avgKcal == c.avgKcal, "\(c.name): summary")
    }
  }

  @Test func fourSignificantDigitsAsToPrecision() {
    for s in File.shared.export.sig { #expect(Export.sig(s.x) == s.out, "\(s.x)") }
  }

  @Test func presetRanges() {
    for p in File.shared.export.presets {
      let r = Export.presetRange(Export.Preset(rawValue: p.preset)!, today: p.today)
      #expect(r.from == p.from && r.to == p.to, "\(p.preset) from \(p.today)")
    }
  }

  @Test func fileNames() {
    #expect(Export.fileName(from: "2026-11-02", to: "2026-11-08", csv: nil) == "nutrition_2026-11-02_2026-11-08.json")
    #expect(Export.fileName(from: "2026-11-02", to: "2026-11-08", csv: .meal) == "nutrition_2026-11-02_2026-11-08_per-meal.csv")
  }
}
