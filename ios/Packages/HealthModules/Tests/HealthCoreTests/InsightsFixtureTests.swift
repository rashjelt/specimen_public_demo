// Step 7a's fixed answers (ios/Fixtures/web-logic.json → insights): the
// protein threshold and feedings, Pearson r,
// NNR 2023 reference values and EFSA upper levels, fiber and micronutrient
// gaps, and sleep regularity + approximate SRI.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let insights: I
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private func near(_ a: Double?, _ b: Double?) -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let x?, let y?): return abs(x - y) <= 1e-9 * max(1, abs(y))
  default: return false
  }
}

private struct JMicro: Decodable {
  let key, name, unit: String
  let amount: Double
  var m: Micro { Micro(key: key, name: name, unit: unit, amount: amount) }
}

private struct JGapItem: Decodable {
  let grams, kcal_100g: Double
  let fiber_100g: Double?
  let micros_100: [JMicro]
  let substance: String?
  var item: GapItem {
    GapItem(
      grams: grams, kcal100g: kcal_100g, fiber100g: fiber_100g, micros100: micros_100.map(\.m), substance: substance)
  }
}

private struct JGapExtra: Decodable {
  let items: [JGapItem]
  let intake: [JMicro]
  var extra: GapExtra { GapExtra(items: items.map(\.item), intake: intake.map(\.m)) }
}

private struct I: Decodable {
  struct ProteinOut: Decodable { let adequate, meals: Int }
  struct ProteinCase: Decodable { let bodyKg, thresholdG: Double; let meals: [Double]; let out: ProteinOut }
  struct JMeal: Decodable { let atMs: Double?; let protein: Double }
  struct JFeeding: Decodable { let meals: [Int]; let protein: Double; let met: Bool }
  struct FeedingOut: Decodable { let feedings: [JFeeding]; let adequate, count: Int }
  struct FeedingCase: Decodable { let thresholdG: Double; let meals: [JMeal]; let out: FeedingOut }
  struct PearsonCase: Decodable { let xs, ys: [Double]; let out: Double? }

  struct JNnrVal: Decodable {
    let key, name, unit, kind: String
    let amount: Double
    let perMJ: Bool?
    let note: String?
  }
  struct JUpper: Decodable {
    let key, unit, scope: String
    let amount: Double
  }
  struct NnrCase: Decodable {
    let sex: String
    let age: Int
    let group: String?
    let values: [JNnrVal]?
    let upper: [JUpper]?
  }

  struct JAbove: Decodable {
    let key, unit, scope: String
    let amount, avg: Double
  }
  struct JGap: Decodable {
    let key, name, unit, kind, status: String
    let avg, target, pct, coverage: Double
    let note: String?
    let aboveUpper: JAbove?
  }
  struct JGapOut: Decodable {
    let avgKcal: Double
    let gaps: [JGap]
    let withSupplements: Bool
  }
  struct GapCase: Decodable {
    let name: String
    let days: [[JGapItem]]
    let extra: [JGapExtra?]?
    let upper: Bool
    let out: JGapOut?
  }

  struct ClockCase: Decodable { let iso: String; let local, bed: Double }
  struct BandCase: Decodable { let sd: Double; let out: String }
  struct JNight: Decodable {
    let day, source: String
    let bedtimeStart, bedtimeEnd: String?
    let asleepS, hrv, sleepScore, readiness, lowestHr: Double?
    var night: Night {
      Night(
        day: day, source: Device(rawValue: source)!, bedtimeStart: bedtimeStart, bedtimeEnd: bedtimeEnd,
        asleepS: asleepS, hrv: hrv, sleepScore: sleepScore, readiness: readiness, lowestHr: lowestHr)
    }
  }
  struct JLate: Decodable { let day, bedtimeStart, bedtimeEnd: String }
  struct JRegOut: Decodable {
    let nights: Int
    let bedSd, wakeSd, bedSdAll, wakeSdAll, avgBed, avgWake: Double
    let band: String
    let lateNights: [JLate]
    let lateNightsFrequent: Bool
  }
  struct RegCase: Decodable {
    let name, today: String
    let nights: [JNight]
    let out: JRegOut?
  }

  let protein: [ProteinCase]
  let feedings: [FeedingCase]
  let pearsons: [PearsonCase]
  let nnr: [NnrCase]
  let gaps: [GapCase]
  let clockIsos: [ClockCase]
  let bands: [BandCase]
  let regularity: [RegCase]
}

@Suite struct InsightsFixtureTests {
  fileprivate let f = File.shared.insights

  @Test func proteinAndCorrelationsMatchTheWeb() {
    for c in f.protein {
      let th = Nutrition.proteinMealThreshold(c.bodyKg)
      #expect(th == c.thresholdG)
    }
    for c in f.feedings {
      let o = Insights.proteinFeedings(c.meals.map { ($0.atMs, $0.protein) }, thresholdG: c.thresholdG)
      #expect(o.adequate == c.out.adequate && o.count == c.out.count)
      #expect(o.feedings.map(\.meals) == c.out.feedings.map(\.meals))
      #expect(o.feedings.map(\.protein) == c.out.feedings.map(\.protein))
      #expect(o.feedings.map(\.met) == c.out.feedings.map(\.met))
    }
    for c in f.pearsons {
      #expect(near(Insights.pearson(c.xs, c.ys), c.out))
    }
  }

  /// The age groups, names, units, kinds and notes against the web; the
  /// amounts are tested against the published tables in `NnrTableTests`
  /// (2026-12-07: the fixture keeps sodium 2300, the app's limit is 2000).
  @Test func nnrReferenceValuesAndUpperLevelsMatchTheWeb() {
    for c in f.nnr {
      let sex = Sex(rawValue: c.sex)!
      #expect(Nnr.ageGroup(c.age)?.rawValue == c.group)
      let vals = Nnr.values(sex: sex, age: c.age)
      let up = Nnr.upperLevels(age: c.age)
      #expect((vals == nil) == (c.values == nil))
      #expect((up == nil) == (c.upper == nil))
      if let vals, let expected = c.values {
        #expect(vals.count == expected.count)
        for (a, b) in zip(vals, expected) {
          // Departure from the web (2026-11-23): iron's note is for women only,
          // the menstruation one under 51; the web's for women 51+ stays.
          let note =
            a.key != "iron" ? b.note : sex == .male ? nil : c.age < 51 ? Nnr.ironMenstruatingNote : b.note
          #expect(
            a.key == b.key && a.name == b.name && a.unit == b.unit && a.kind.rawValue == b.kind
              && a.perMJ == (b.perMJ ?? false) && a.note == note,
            "\(c.sex) \(c.age) \(a.key)")
        }
      }
      if let up, let expected = c.upper {
        #expect(up.count == expected.count)
        for (a, b) in zip(up, expected) {
          #expect(a.key == b.key && a.unit == b.unit && a.scope.rawValue == b.scope && near(a.amount, b.amount))
        }
      }
    }
  }

  @Test func nutrientGapsMatchTheWeb() {
    // The web's values table: the app's, with the web's sodium limit of
    // 2300 mg (the fixture's mealsOnly, suppAllScope and suppScopeOver
    // cases were made with it; the app's is 2000 since 2026-12-07).
    let refValues = Nnr.values(sex: .male, age: 30)!.map { v in
      v.key == "sodium"
        ? NnrValue(key: v.key, name: v.name, unit: v.unit, kind: v.kind, amount: 2300, perMJ: v.perMJ, note: v.note) : v
    }
    let refUpper = Nnr.upperLevels(age: 30)
    for c in f.gaps {
      let res = NutrientGaps.compute(
        days: c.days.map { $0.map(\.item) }, values: refValues,
        extra: c.extra?.map { $0?.extra } ?? [], upper: c.upper ? refUpper : nil)
      if let expected = c.out {
        let r = try! #require(res, "\(c.name)")
        #expect(near(r.avgKcal, expected.avgKcal) && r.withSupplements == expected.withSupplements, "\(c.name)")
        #expect(r.gaps.count == expected.gaps.count, "\(c.name)")
        for (a, b) in zip(r.gaps, expected.gaps) {
          #expect(
            a.key == b.key && a.name == b.name && a.unit == b.unit && a.kind.rawValue == b.kind
              && a.status.rawValue == b.status && near(a.avg, b.avg) && near(a.target, b.target)
              && near(a.pct, b.pct) && near(a.coverage, b.coverage) && a.note == (a.key == "iron" ? nil : b.note),  // a man: no iron note (2026-11-23)
            "\(c.name) \(a.key)")
          #expect((a.aboveUpper == nil) == (b.aboveUpper == nil), "\(c.name) \(a.key) upper")
          if let au = a.aboveUpper, let bu = b.aboveUpper {
            #expect(
              au.key == bu.key && au.unit == bu.unit && au.scope.rawValue == bu.scope
                && near(au.amount, bu.amount) && near(au.avg, bu.avg),
              "\(c.name) \(a.key) upper values")
          }
        }
      } else {
        #expect(res == nil, "\(c.name)")
      }
    }
  }

  @Test func sleepRegularityAndSriMatchTheWeb() {
    for c in f.clockIsos {
      #expect(FoodDay.localMinutes(c.iso) == c.local, "\(c.iso)")
      #expect(SleepRegularity.bedMinutes(c.iso) == c.bed, "\(c.iso)")
    }
    for c in f.bands {
      #expect(SleepRegularity.sdBand(c.sd).rawValue == c.out)
    }
    for c in f.regularity {
      let nights = c.nights.map(\.night)
      let r = SleepRegularity.compute(nights, today: c.today)
      if let expected = c.out {
        let got = try! #require(r, "\(c.name)")
        #expect(got.nights == expected.nights && got.band.rawValue == expected.band, "\(c.name)")
        // The fixture's nights have no onset, so their onset is the bedtime start.
        #expect(near(got.onsetSd, expected.bedSd) && near(got.wakeSd, expected.wakeSd), "\(c.name)")
        #expect(near(got.onsetSdAll, expected.bedSdAll) && near(got.wakeSdAll, expected.wakeSdAll), "\(c.name)")
        #expect(near(got.avgBed, expected.avgBed) && near(got.avgWake, expected.avgWake), "\(c.name)")
        #expect(near(got.avgOnset, expected.avgBed), "\(c.name)")
        #expect(got.lateNightsFrequent == expected.lateNightsFrequent, "\(c.name)")
        #expect(got.lateNights.map(\.day) == expected.lateNights.map(\.day), "\(c.name)")
        #expect(got.lateNights.map(\.bedtimeStart) == expected.lateNights.map(\.bedtimeStart), "\(c.name)")
        #expect(got.lateNights.map(\.bedtimeEnd) == expected.lateNights.map(\.bedtimeEnd), "\(c.name)")
      } else {
        #expect(r == nil, "\(c.name)")
      }
    }
  }
}
