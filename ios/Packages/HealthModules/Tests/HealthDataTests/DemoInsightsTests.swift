// What the demo's analyses and food lists show (docs/demo-mode-plan.md, "The
// patterns" and "Meals"): Insights finds each pattern the year is made with,
// its two alcohol lines agree, and her foods carry what their USDA link adds.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let appFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("HealthApp")
private let foodTables = try! FoodTablesFile(path: appFolder.appendingPathComponent("FoodTables.sqlite").path)

/// Sat 21.11.2026 14:00 Helsinki.
private let now = Timestamp.parse("2026-11-21T12:00:00Z")!

private func demo() throws -> LocalDatabase {
  let database = try LocalDatabase(userId: Demo.userId, writer: DatabaseQueue())
  try Demo.fill(database, foodTables: foodTables, now: now)
  return database
}

@Suite struct DemoInsightsTests {

  /// A night's alcohol for its effect, half by the drinks and half by the
  /// alcohol during sleep, 4 ‰ × h of it as 1 g/kg (by hand, decisions.md
  /// 2026-11-29): a usual night out, 1.0 g/kg and 4 ‰ × h → 0.5 + 0.5 = 1.0;
  /// two glasses with dinner, 0.4 g/kg and none left at sleep → 0.2;
  /// a late night, 1.2 g/kg and 6 ‰ × h → 0.6 + 0.75 = 1.35.
  @Test func alcoholCountsByDrinksAndByTheNight() {
    #expect(abs(DemoYear.alcoholNight(gPerKg: 1.0, load: 4) - 1.0) < 1e-9)
    #expect(abs(DemoYear.alcoholNight(gPerKg: 0.4, load: 0) - 0.2) < 1e-9)
    #expect(abs(DemoYear.alcoholNight(gPerKg: 1.2, load: 6) - 1.35) < 1e-9)
  }

  /// Insights' two alcohol lines, per drink and per ‰ × hour of alcohol
  /// during sleep, point the same way on each period it offers (2026-11-29:
  /// HRV read lower per drink and higher per ‰ × hour), and caffeine's
  /// falling asleep reads per 100 mg what the demo puts on 100 mg (16 min;
  /// it read 37).
  @Test func insightsLinesAgree() throws {
    let database = try demo()
    let dose = try database.writer.read { try Readouts.doseData($0, now: now) }
    let today = FoodDay.dayKey(now)
    let opts = DoseOptions.phone(dose.caffeineLevel)
    // 90, 180 and 365 days: the periods on the screen (SubstancesSleepCard.periods).
    for days in [90, 180, 365] {
      let nights = Dose.inPeriod(dose.substanceNights, today: today, days: days)
      for (outcome, sign) in [(DoseOutcome.hrv, -1.0), (.hr, 1), (.rem, -1)] {
        let r = Dose.response(nights, .alcohol, outcome, opts)
        guard case .regression(let drinks, _) = r.kind, let load = r.load else {
          Issue.record("\(days) days: no alcohol result for \(outcome)"); continue
        }
        #expect(drinks.effect.estimate * sign > 0, "\(days) days, \(outcome): per drink \(drinks.effect.estimate)")
        #expect(load.fit.effect.estimate * sign > 0, "\(days) days, \(outcome): per ‰ × hour \(load.fit.effect.estimate)")
      }
      guard case .regression(let latency, _) = Dose.response(nights, .caffeine, .latency, opts).kind else {
        Issue.record("\(days) days: no caffeine result"); continue
      }
      let shown = Dose.shown(.latency, latency.effect.estimate)
      #expect((8...24).contains(shown), "\(days) days: falling asleep \(shown) min per 100 mg")
    }
  }

  /// A food's micronutrients as the ingredient form fills them from a
  /// Fineli and a USDA pick (2026-11-29): Fineli first, the USDA food for
  /// what Fineli lacks. Oat flakes by the tables' own rows: leucine 0.98 g
  /// per 100 g from USDA 173904 (Fineli lists no leucine); tryptophan stays
  /// Fineli's.
  @Test func foodsTakeAminoAcidsFromUsda() throws {
    let table = try DemoLibrary.tableFoods(foodTables)
    let oats = try #require(table["oats"]).micros
    let leucine = try #require(oats.first { $0.name == "Leucine" })
    #expect(leucine.amount == 0.98 && leucine.unit == "g" && leucine.source == "usda:173904")
    #expect(oats.first { $0.name == "Tryptophan" }?.source == "fineli:153")
    // Selenium, iodine and vitamin D never from USDA where Fineli has them.
    for (key, t) in table {
      for m in t.micros where FoodTables.nordicOnly.contains(m.key) {
        #expect(m.source?.hasPrefix("fineli:") == true, "\(key): \(m.key) from \(m.source ?? "-")")
      }
    }
    // Her protein foods with a link carry leucine.
    for key in ["tofu", "tempeh", "lentils", "chickpeas", "kidneyBeans", "egg", "soyProtein", "salmon", "skyr"] {
      #expect(table[key]?.micros.contains { $0.name == "Leucine" && $0.amount > 0 } == true, "\(key) has no leucine")
    }
    // A link's protein within the crosswalk's tolerance of Fineli's (10 % or
    // 2 g, scripts/food-tables.mts): the amino acids it brings follow the protein.
    for f in DemoLibrary.foods {
      guard let code = f.usda else { continue }
      let fineli = try #require(try foodTables.food(.fineli, code: f.code)?.macro(.protein))
      let usda = try #require(try foodTables.food(.usda, code: code)?.macro(.protein))
      #expect(abs(usda - fineli) <= max(2, 0.1 * fineli), "\(f.name): protein \(fineli) g in Fineli, \(usda) g in USDA \(code)")
    }
  }

  /// Insights finds each pattern the demo is made with (docs/demo-mode-plan.md):
  /// the night out, the late pouch, the late energy drink, the late meal and
  /// her supplements, also over the 180 days Insights opens on. A change to
  /// the demo or to the analyses that hides one fails here.
  @Test func insightsFindsEachPattern() throws {
    let database = try demo()
    let dose = try database.writer.read { try Readouts.doseData($0, now: now) }
    let today = FoodDay.dayKey(now)
    let opts = DoseOptions.phone(dose.caffeineLevel)
    for days in [180, 365] {
      let nights = Dose.inPeriod(dose.substanceNights, today: today, days: days)
      func substance(_ s: DoseSubstance, _ o: DoseOutcome) -> DoseFit? {
        if case .regression(let f, _) = Dose.response(nights, s, o, opts).kind { return f }
        return nil
      }
      // Per drink or per alcohol left during sleep (Insights shows both, from
      // one fit, and the two move together): either may carry HRV.
      let load = Dose.response(nights, .alcohol, .hrv, opts).load?.fit.effect.high ?? 0
      #expect(
        (substance(.alcohol, .hrv)?.effect.high ?? 0) < 0 || load < 0, "\(days) days: a night out lowers HRV")
      #expect((substance(.alcohol, .hr)?.effect.low ?? 0) > 0, "\(days) days: a night out raises heart rate")
      // Since 2026-11-29 she gets home sooner, so the alcohol left at sleep
      // follows the drinks more closely and may carry REM in their place.
      let remLoad = Dose.response(nights, .alcohol, .rem, opts).load?.fit.effect.high ?? 0
      #expect(
        (substance(.alcohol, .rem)?.effect.high ?? 0) < 0 || remLoad < 0, "\(days) days: a night out lowers REM")
      #expect((substance(.nicotine, .latency)?.effect.low ?? 0) > 0, "\(days) days: a late pouch delays sleep")
      #expect((substance(.nicotine, .deep)?.effect.high ?? 0) < 0, "\(days) days: a late pouch shortens deep sleep")
      #expect((substance(.nicotine, .hr)?.effect.low ?? 0) > 0, "\(days) days: a late pouch raises heart rate")
      // Her late energy drinks leave enough caffeine at sleep to count (2026-11-28).
      #expect((substance(.caffeine, .latency)?.effect.low ?? 0) > 0, "\(days) days: late caffeine delays sleep")
      #expect((substance(.caffeine, .efficiency)?.effect.high ?? 0) < 0, "\(days) days: late caffeine lowers efficiency")
      #expect((substance(.caffeine, .deep)?.effect.high ?? 0) < 0, "\(days) days: late caffeine shortens deep sleep")
      // Per hour from the last meal to bed: a later meal, a higher heart rate and less deep sleep.
      let all = Dose.inPeriod(dose.nights, today: today, days: days)
      func meal(_ o: DoseOutcome) -> DoseFit? {
        if case .regression(let f) = MealTiming.response(all, o, opts).kind { return f }
        return nil
      }
      #expect((meal(.hr)?.effect.high ?? 0) < 0, "\(days) days: a late meal raises heart rate")
      #expect((meal(.deep)?.effect.low ?? 0) > 0, "\(days) days: a late meal shortens deep sleep")
      // A night with the supplement against one without.
      func supplement(_ name: String, _ o: DoseOutcome) -> DoseFit? {
        guard let s = dose.supplements.first(where: { $0.name == name }) else { return nil }
        if case .regression(let f) = SupplementResponse.response(all, s, o, opts).kind { return f }
        return nil
      }
      #expect((supplement("Magnesium", .deep)?.effect.low ?? 0) > 0, "\(days) days: magnesium adds deep sleep")
      #expect((supplement("Magnesium", .efficiency)?.effect.low ?? 0) > 0, "\(days) days: magnesium raises efficiency")
      #expect((supplement("Vitamin D", .efficiency)?.effect.low ?? 0) > 0, "\(days) days: vitamin D raises efficiency")
      #expect((supplement("Vitamin D", .hr)?.effect.high ?? 0) < 0, "\(days) days: vitamin D lowers heart rate")
    }
    let nights = Dose.inPeriod(dose.substanceNights, today: today, days: 365)
    func substance(_ s: DoseSubstance, _ o: DoseOutcome) -> DoseFit? {
      if case .regression(let f, _) = Dose.response(nights, s, o, opts).kind { return f }
      return nil
    }
    #expect((substance(.alcohol, .rem)?.effect.high ?? 0) < 0, "a night out lowers REM")
    let melatonin = try #require(dose.supplements.first { $0.name == "Melatonin" })
    let all = Dose.inPeriod(dose.nights, today: today, days: 365)
    guard case .regression(let f) = SupplementResponse.response(all, melatonin, .latency, opts).kind else {
      Issue.record("no melatonin result"); return
    }
    #expect(f.effect.high < 0, "melatonin brings sleep sooner")
    guard case .regression(let e) = SupplementResponse.response(all, melatonin, .efficiency, opts).kind else {
      Issue.record("no melatonin efficiency result"); return
    }
    #expect(e.effect.low > 0, "melatonin raises sleep efficiency")
  }
}
