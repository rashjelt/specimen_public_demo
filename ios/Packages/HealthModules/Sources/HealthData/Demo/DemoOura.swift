// The demo's ring: each night's sleep and each day's activity as rows
// shaped like the Oura function's (`oura_daily`, `oura_connection`), with
// the patterns' effects on the night after them. Oura's own readiness and
// sleep scores are private, so here they just follow the night's HRV, heart
// rate and sleep (made up).
import Foundation
import HealthCore

extension DemoYear {
  /// What the evening before a night left for it.
  struct NightInputs {
    var alcoholGPerKg = 0.0
    /// The blood alcohol curve's area over the first 6 h of sleep, ‰ × h (as Insights works it out).
    var alcoholLoad = 0.0
    var caffeineLeftMg = 0.0
    /// Pouches and cigarettes in the 6 h before sleep onset, up to DemoNoise.nicotineMaxPouches.
    var eveningPouches = 0.0
    var lateMeal = false
    var melatonin = false
    /// The evening's magnesium and the morning's vitamin D, taken or not.
    var magnesium = false
    var vitaminD = false
  }

  /// `wake`: the next morning's waking, for the alcohol during sleep (0 without it).
  func inputs(_ d: DemoDay, wake: Double? = nil) -> NightInputs {
    var n = NightInputs()
    let onset = d.bedMs + 12 * 60_000
    let drinks = (d.night?.drinks ?? []) + d.dinnerDrinks
    n.alcoholGPerKg = drinks.reduce(0) { $0 + drinkAlcoholG[$1.kind] } / d.kg
    if let wake, !drinks.isEmpty {
      n.alcoholLoad =
        Bac.duringSleep(
          drinks.map { Bac.Drink(at: $0.at, grams: drinkAlcoholG[$0.kind]) }, from: onset,
          to: min(wake, onset + AlcoholSleep.windowHours * Stats.hourMs), body: Bac.Body(sex: p.sex, weightKg: d.kg))?.load ?? 0
    }
    let doses = (d.coffee.map { (DemoLibrary.coffeeMg, $0) } + d.energy.map { (DemoLibrary.energyDrinkMg, $0) }).compactMap { mg, t -> CaffeineDose? in
      t < onset ? CaffeineDose(mg: mg, hoursBefore: (onset - t) / Stats.hourMs) : nil
    }
    n.caffeineLeftMg = CaffeineClearance.leftOf(doses)
    // A cigarette counts on the night as a pouch does (one nicotine unit each).
    // From sleep onset, as the app's own late mark counts it (LateDoses), so a marked night is a worsened one.
    let evening = (d.pouches + d.cigarettes).filter { $0 >= onset - Marks.nicotineHours * Stats.hourMs && $0 <= onset }.count
    n.eveningPouches = min(DemoNoise.nicotineMaxPouches, Double(evening))
    let lastMeal = d.meals.map(\.at).max()
    n.lateMeal = lastMeal.map { d.bedMs - $0 < MealTiming.splitMin / 60 * Stats.hourMs } ?? false
    n.melatonin = d.melatonin != nil
    n.magnesium = d.supplementsPm != nil
    n.vitaminD = d.supplementsAm != nil
    return n
  }

  /// One `oura_daily` row per day: the night that ended that morning (from
  /// the evening before) and the day's activity.
  func ouraRows(user: String, nowMs: Double) -> [[String: Any]] {
    var rng = DemoRandom(seed: 0x0A7A_0001)
    var rows: [[String: Any]] = []
    for (i, d) in days.enumerated() {
      let synced = isoString(ms: min(nowMs, d.wakeMs + 3_600_000))
      var row: [String: Any] = [
        "user_id": user, "day": d.day, "raw": [String: Any](), "synced_at": synced, "updated_at": synced, "change_xid": 0,
        "steps": Int(jsRound(d.steps)), "active_kcal": Int(jsRound(d.activeKcal)),
        "total_kcal": Int(jsRound(d.activeKcal + d.restingKcal)),
        // About 75 on her usual 9 000 steps, the 50s on a cold's 2 500 (never under 65 until 2026-11-29).
        "activity_score": Int(jsRound(min(99, 45 + d.steps / 300 + rng.normal(4)))),
      ]
      if i > 0, d.wakeMs < nowMs {
        let night = inputs(days[i - 1], wake: d.wakeMs)
        for (k, v) in sleep(night, morning: d, bed: days[i - 1].bedMs, rng: &rng) { row[k] = v }
      }
      rows.append(row)
    }
    return rows
  }

  /// A night's numbers: her normal, the noise, and each pattern's effect.
  /// Her normal is a night with her usual magnesium and vitamin D, so a night
  /// without one loses what it gives. Her cycle and a cold move the ring's
  /// temperature, heart rate and HRV (`morning`).
  private func sleep(_ n: NightInputs, morning: DemoDay, bed: Double, rng: inout DemoRandom) -> [String: Any] {
    typealias E = DemoEffects
    typealias N = DemoNoise
    let wake = morning.wakeMs
    // Part from the drinks, part from the alcohol still there during sleep,
    // so both of Insights' alcohol lines point the same way.
    // In a straight line with no plateau, as Pietilä 2018 models it (the cap went 2026-12-08).
    let alcohol = Self.alcoholNight(gPerKg: n.alcoholGPerKg, load: n.alcoholLoad)
    let caffeine = n.caffeineLeftMg / E.caffeineAtSleepMg
    let pouch = n.eveningPouches
    let meal = n.lateMeal ? 1.0 : 0
    let melatonin = n.melatonin ? 1.0 : 0
    let noMagnesium = n.magnesium ? 0 : 1.0
    let noVitaminD = n.vitaminD ? 0 : 1.0
    let luteal = morning.luteal ? 1.0 : 0
    let ill = morning.ill
    let hrv =
      p.hrv + E.alcoholHrvMs * alcohol + E.caffeineHrvMs * caffeine + E.nicotineHrvMs * pouch
      + E.lateMealHrvMs * meal + E.melatoninHrvMs * melatonin - E.magnesiumHrvMs * noMagnesium - E.vitaminDHrvMs * noVitaminD
      + N.lutealHrvMs * luteal + N.illHrvMs * ill + rng.normal(N.hrvMs)
    // A night's patterns add up, but her lowest heart rate eases off below
    // `hrCeilingBpm` over her usual (review, 2026-11-29: a night out reached 97).
    let ceiling = p.lowestHr + Self.hrCeilingBpm
    let lowestHr =
      ceiling
      - Self.soft(
        ceiling
          - (p.lowestHr + E.alcoholHrBpm * alcohol + E.caffeineHrBpm * caffeine + E.nicotineHrBpm * pouch
            + E.lateMealHrBpm * meal + E.melatoninHrBpm * melatonin - E.magnesiumHrBpm * noMagnesium
            - E.vitaminDHrBpm * noVitaminD + N.lutealHrBpm * luteal + N.illHrBpm * ill + rng.normal(N.hrBpm)),
        floor: 0, width: 5)
    let latencyMin = Self.soft(
      p.latencyMin + E.alcoholLatencyMin * alcohol + E.caffeineLatencyMin * caffeine + E.nicotineLatencyMin * pouch
        + E.lateMealLatencyMin * meal + E.melatoninLatencyMin * melatonin - E.magnesiumLatencyMin * noMagnesium
        - E.vitaminDLatencyMin * noVitaminD + rng.normal(N.latencyMin), floor: 2, width: 3)
    // Room above her ordinary 93 % for melatonin's +6 (review of 2026-11-29's merge).
    let rawEfficiency = min(
      99,
      Self.soft(
        p.efficiencyPct + E.alcoholEfficiencyPct * alcohol + E.caffeineEfficiencyPct * caffeine
          + E.nicotineEfficiencyPct * pouch + E.lateMealEfficiencyPct * meal + E.melatoninEfficiencyPct * melatonin
          - E.magnesiumEfficiencyPct * noMagnesium - E.vitaminDEfficiencyPct * noVitaminD
          + rng.normal(N.efficiencyPct), floor: 58, width: 5))
    // Never more sleep than the time in bed after falling asleep.
    let inBedS = (wake - bed) / 1000
    let totalS = min(inBedS * rawEfficiency / 100, inBedS - latencyMin * 60)
    let efficiency = 100 * totalS / inBedS
    // Her usual deep and REM sleep shrink with a short night; the patterns move them from there.
    let fit = min(1.15, max(0.4, totalS / Self.ordinarySleepS))
    var deepS =
      Self.soft(
        p.deepMin * fit + E.alcoholDeepMin * alcohol + E.caffeineDeepMin * caffeine + E.nicotineDeepMin * pouch
          + E.lateMealDeepMin * meal + E.melatoninDeepMin * melatonin - E.magnesiumDeepMin * noMagnesium
          - E.vitaminDDeepMin * noVitaminD + rng.normal(N.deepMin), floor: 15, width: 8) * 60
    var remS =
      Self.soft(
        p.remMin * fit + E.alcoholRemMin * alcohol + E.caffeineRemMin * caffeine + E.nicotineRemMin * pouch
          + E.lateMealRemMin * meal + E.melatoninRemMin * melatonin - E.magnesiumRemMin * noMagnesium
          - E.vitaminDRemMin * noVitaminD + rng.normal(N.remMin), floor: 6, width: 10) * 60 + rng.unit() * 6 * 60
    // Light sleep stays at least 45 % of the night, deep at most 30 % (review, 2026-11-29).
    deepS = min(deepS, Self.deepMaxShare * totalS)
    if deepS + remS > Self.deepRemMaxShare * totalS {
      let k = Self.deepRemMaxShare * totalS / (deepS + remS)
      deepS *= k
      remS *= k
    }
    // The sleep score follows the hours and the efficiency; readiness the
    // night's HRV and heart rate and that score (review, 2026-11-29: 4 h of
    // sleep had a readiness of 80).
    // Past 8 h more sleep adds nothing, so a long night scores in the low 90s, not 98.
    let sleepScore = 82 + (min(totalS / 60, 480) - 440) / 7 + 0.6 * (efficiency - 86) + rng.normal(3)
    let readiness = 89 + 0.6 * (hrv - p.hrv) - 1.0 * (lowestHr - p.lowestHr) + 0.35 * (sleepScore - 78) + rng.normal(3)
    let temp = (luteal > 0 ? N.lutealTempC : N.follicularTempC) + N.illTempC * ill + rng.normal(0.1)
    func int(_ x: Double) -> Int { Int(jsRound(x)) }
    func score(_ x: Double) -> Int { int(min(99, Self.soft(x, floor: 30, width: 6))) }
    return [
      "bedtime_start": isoString(ms: bed), "bedtime_end": isoString(ms: wake), "time_in_bed_s": int(inBedS),
      "total_sleep_s": int(totalS), "deep_s": int(deepS), "rem_s": int(remS), "light_s": int(max(0, totalS - deepS - remS)),
      "latency_s": int(latencyMin * 60), "efficiency": int(efficiency), "hrv_avg": int(Self.soft(hrv, floor: 10, width: 6)),
      "lowest_hr": int(lowestHr), "avg_hr": jsRound((lowestHr + 6 + rng.normal(1)) * 10) / 10,
      "readiness_score": score(readiness), "sleep_score": score(sleepScore),
      "temp_deviation": jsRound(temp * 100) / 100,
    ]
  }

  /// An ordinary night's sleep, where her usual deep and REM minutes hold.
  static let ordinarySleepS = 7.5 * 3600.0
  static let deepMaxShare = 0.3
  static let deepRemMaxShare = 0.55
  static let hrCeilingBpm = 30.0

  /// A night's alcohol in g/kg for its effect: part by the drinks, part by
  /// the alcohol during sleep (‰ × h), `alcoholLoadPerGPerKg` of it as 1 g/kg.
  static func alcoholNight(gPerKg: Double, load: Double) -> Double {
    let share = DemoEffects.alcoholSleepShare
    return (1 - share) * gPerKg + share * load / DemoEffects.alcoholLoadPerGPerKg
  }

  /// `x`, eased onto `floor` instead of stopping at it, so bad nights don't
  /// stack on one value (review, 2026-11-29: REM 5 on 16 nights).
  static func soft(_ x: Double, floor: Double, width: Double) -> Double {
    let z = (x - floor) / width
    return floor + width * (z > 30 ? z : log(1 + exp(z)))
  }

  /// The ring connected a year ago, its history fetched.
  func ouraConnection(user: String, nowMs: Double) -> [String: Any] {
    let first = days.first.map { isoString(ms: $0.wakeMs - 86_400_000) } ?? isoString(ms: nowMs)
    let now = isoString(ms: nowMs)
    return [
      "user_id": user, "connected_at": first, "last_sync_at": now, "history_from": days.first?.day ?? "",
      "history_done_at": first, "activity_backfill_at": first, "updated_at": now, "change_xid": 0,
    ]
  }
}
