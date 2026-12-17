// Maintenance learning (Energy.swift has the rest): the 4-week checks, the
// Kalman-style learned correction and the recent days' burn. Checked
// against the fixed cases in ios/Fixtures/web-logic.json (GoalFixtureTests).
import Foundation

extension Energy {
  // MARK: Maintenance learning

  public static let windowDays = 28  // science: decisions.md 2026-11-22
  /// The fixtures' checks: the last 12 Sundays.
  public static let updateWeeks = 12
  /// The iPhone's: every 4-week check inside the last 180 days (2026-11-18).
  public static let learnDays = 180  // science: decisions.md 2026-11-22
  /// The days before today whose burn the energy balance uses (`recentDays`).
  public static let recentBurnDays = 7  // science: decisions.md 2026-12-07
  /// Days of food, weight and activity the iPhone's readouts load for it.
  public static let historyDays = learnDays + 7
  public enum Kalman {
    public static let startSd = 300.0  // science: decisions.md 2026-11-22
    public static let driftSd = 50.0  // science: decisions.md 2026-11-22
    /// A logged day's intake error, for weighed logging (the phone).
    public static let intakeDaySd = 200.0  // science: decisions.md 2026-12-07
    /// The web's value, which the fixtures were made with.
    public static let webIntakeDaySd = 300.0
    public static let weighNoiseKg = 0.5  // science: decisions.md 2026-11-22
    /// The weight trend's smoothing, so its noise is the trend's own.
    public static let trendAlpha = WeightTrend.alpha
    public static let overlap = Double(windowDays) / 7
    public static let maxStep = 200.0  // science: decisions.md 2026-11-22
  }
  public static let tefShare = 0.1  // science: decisions.md 2026-11-21

  public static func withTef(_ kcal: Double) -> Double { kcal / (1 - tefShare) }

  public static func measurementSd(
    loggedDays: Int, spanDays: Int, weighIns: Int, intakeDaySd: Double = Kalman.intakeDaySd
  ) -> Double {
    let intakeVar = intakeDaySd * intakeDaySd / Double(max(1, loggedDays))
    let a = Kalman.trendAlpha
    let endSd =
      Kalman.weighNoiseKg * (a / (2 - a)).squareRoot()
      * (Double(windowDays) / Double(max(1, min(weighIns, windowDays)))).squareRoot()
    let k = kcalPerKg / Double(max(1, spanDays))
    let trendVar = 2 * endSd * endSd * k * k
    return ((intakeVar + trendVar) * Kalman.overlap).squareRoot()
  }

  public static func kalmanStep(x: Double, p: Double, measured: (gap: Double, sd: Double)?) -> (x: Double, p: Double, gain: Double) {
    let p1 = p + Kalman.driftSd * Kalman.driftSd
    guard let m = measured else { return (x, p1, 0) }
    let r = m.sd * m.sd
    let gain = p1 / (p1 + r)
    let step = max(-Kalman.maxStep, min(Kalman.maxStep, gain * (m.gap - x)))
    return (x + step, (1 - gain) * p1, gain)
  }

  private static func mainSource(_ days: [DayActivity]) -> Device {
    days.filter { $0.source == .appleWatch }.count * 2 >= days.count ? .appleWatch : .oura
  }

  /// `learnDays` nil and `digestionFromEaten` false: the older rule the
  /// fixtures were made with. The iPhone passes `learnDays` and true (2026-11-18):
  /// every 4-week check inside the last `learnDays` days, and digestion as
  /// 10 % of what was eaten, so a fasting day has almost none.
  public static func estimateMaintenance(
    today: String, intakeByDay: [String: Double], trend: [TrendPoint], activity: [DayActivity], profile: ProfileBasics,
    learnDays: Int? = nil, digestionFromEaten: Bool = false
  ) -> Maintenance? {
    var byDay: [String: DayActivity] = [:]
    for a in activity { byDay[a.day] = a }
    let useProfile = profile.complete
    let deviceResting = restingFullDay(activity, today: today)

    func restingOn(_ day: String) -> Double? {
      if useProfile {
        guard let kg = (WeightTrend.on(trend, day) ?? trend.first)?.trend else { return nil }
        return mifflinStJeor(
          sex: profile.sex!, kg: kg, heightCm: profile.heightCm!, age: Double(ageOn(profile.birthDate!, day)))
      }
      if let r = byDay[day]?.restingKcal, r > 0 { return r }
      return deviceResting?.kcal
    }
    // The iPhone (2026-11-18): a past day with 0 activity is a day the ring
    // wasn't worn, so it counts as no data, not as no activity.
    let phone = learnDays != nil
    // A day the ring was worn under 80 % of (2026-11-18, `WearFill.minWorn`)
    // doesn't teach it either: its gaps hold only the usual activity.
    func counts(_ a: DayActivity) -> Bool {
      guard let k = a.activeKcal else { return false }
      return !phone || (k > 0 && !(a.wear?.tooShort ?? false))
    }
    func activeOn(_ day: String) -> Double? { byDay[day].flatMap { counts($0) ? $0.activeKcal : nil } }
    func activeAvg(_ to: String) -> (kcal: Double, days: [DayActivity])? {
      let lo = FoodDay.addDays(to, -windowDays)
      let days = activity.filter { $0.day <= to && $0.day > lo && counts($0) }
      guard let avg = Stats.mean(days.map { $0.activeKcal! }) else { return nil }
      return (avg, days)
    }
    /// Resting and activity on a day, before digestion.
    func burnOn(_ day: String, _ typical: Double) -> Double? {
      guard let r = restingOn(day) else { return nil }
      return r + (activeOn(day) ?? typical)
    }
    // With a ring, 4 weeks without its data can't tell activity
    // from the learned part, so that check is skipped (the iPhone).
    let hasDevice = phone && activity.contains(where: counts)
    func predictOn(_ day: String, _ typical: Double) -> Double? { burnOn(day, typical).map(withTef) }

    let lastSunday = FoodDay.addDays(FoodDay.weekStart(today), -1)
    var ends: [String] = []
    if let learnDays {
      let earliest = FoodDay.addDays(today, -learnDays)
      var to = lastSunday
      while FoodDay.addDays(to, -(windowDays - 1)) >= earliest {
        ends.insert(to, at: 0)
        to = FoodDay.addDays(to, -7)
      }
    } else {
      ends = stride(from: updateWeeks - 1, through: 0, by: -1).map { FoodDay.addDays(lastSunday, -7 * $0) }
    }
    var x = 0.0
    var p = Kalman.startSd * Kalman.startSd
    var updates = 0
    for to in ends {
      let measured = estimateTdee(intakeByDay: intakeByDay, trend: trend, to: to, days: windowDays)
      let windowActive = activeAvg(to)
      let typical = windowActive?.kcal ?? 0
      var predicted: Double?
      if let m = measured.estimate, !hasDevice || windowActive != nil {
        let days = (0..<windowDays).map { FoodDay.addDays(to, -$0) }
        if digestionFromEaten {
          // The measurement takes an unlogged day as the logged average, so
          // the window's digestion is 10 % of that average.
          predicted = Stats.mean(days.compactMap { burnOn($0, typical) }).map { $0 + tefShare * m.avgIntake }
        } else {
          predicted = Stats.mean(days.compactMap { predictOn($0, typical) })
        }
      }
      guard let m = measured.estimate, let pred = predicted else {
        if updates > 0 { (x, p, _) = kalmanStep(x: x, p: p, measured: nil) }
        continue
      }
      let from = FoodDay.addDays(to, -(windowDays - 1))
      let weighIns = trend.filter { $0.date >= from && $0.date <= to }.count
      (x, p, _) = kalmanStep(
        x: x, p: p,
        measured: (
          m.tdee - pred,
          measurementSd(
            loggedDays: m.loggedDays, spanDays: m.spanDays, weighIns: weighIns,
            intakeDaySd: phone ? Kalman.intakeDaySd : Kalman.webIntakeDaySd)
        ))
      updates += 1
    }
    let correction = x

    let yesterday = FoodDay.addDays(today, -1)
    guard let restingToday = useProfile ? restingOn(today) : deviceResting?.kcal else { return nil }
    let typicalActive = activeAvg(yesterday).map {
      Maintenance.Typical(kcal: $0.kcal, days: $0.days.count, source: mainSource($0.days))
    }
    let typical = typicalActive?.kcal ?? 0
    var recent: [(day: String, kcal: Double)] = []
    for i in 0..<recentBurnDays {
      let day = FoodDay.addDays(yesterday, -i)
      if typicalActive != nil && activeOn(day) == nil { continue }
      guard let b = burnOn(day, 0) else { continue }
      if digestionFromEaten {
        let eaten = intakeByDay[day]
        recent.append((day, eaten.map { b + correction + tefShare * $0 } ?? withTef(b + correction)))
      } else {
        recent.append((day, withTef(b) + correction))
      }
    }
    // Eating at maintenance: burn = resting + activity + learned + 10 % of
    // what's eaten, and eaten = burn, so burn = (…) / 0.9 (the iPhone).
    let kcal = digestionFromEaten ? withTef(restingToday + typical + correction) : withTef(restingToday + typical) + correction
    let without = digestionFromEaten ? withTef(restingToday + correction) : withTef(restingToday) + correction
    var m = Maintenance(
      resting: .init(kcal: restingToday, from: useProfile ? "profile" : deviceResting!.source.rawValue),
      typicalActive: typicalActive, tef: kcal - restingToday - typical - correction, correction: correction,
      // The iPhone's number divides the learned part by 0,9, so its ± too.
      uncertainty: digestionFromEaten ? withTef(p.squareRoot()) : p.squareRoot(), updates: updates, kcal: kcal,
      measured: estimateTdee(intakeByDay: intakeByDay, trend: trend, to: yesterday, days: windowDays),
      recentDays: recent)
    m.withoutActivity = without
    m.digestionFromEaten = digestionFromEaten
    if updates == 0 && learnDays != nil {
      m.weeksToLearn = weeksToLearn(today: today, intakeByDay: intakeByDay, trend: trend)
    }
    return m
  }

  /// Weeks until the first 4-week check can count, if food and weight are
  /// logged every day from today: the check on a Sunday needs food on 70 %
  /// of its 28 days and a weigh-in on or before its first day (its last
  /// is today's or later, so 10 days apart).
  public static func weeksToLearn(today: String, intakeByDay: [String: Double], trend: [TrendPoint]) -> Int {
    let lastSunday = FoodDay.addDays(FoodDay.weekStart(today), -1)
    let need = Int((Tdee.minCoverage * Double(windowDays)).rounded(.up))
    for k in 1...5 {
      let to = FoodDay.addDays(lastSunday, 7 * k)
      let from = FoodDay.addDays(to, -(windowDays - 1))
      let logged = (0..<windowDays).filter { i in
        let d = FoodDay.addDays(from, i)
        return d >= today || intakeByDay[d] != nil
      }.count
      let weighed = from >= today || WeightTrend.on(trend, from) != nil
      if logged >= need && weighed { return k }
    }
    // A window wholly from today on always passes (k = 5 at the latest).
    return 5
  }
}
