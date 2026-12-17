// Maintenance calories and the daily calorie goal (step 4b): one activity
// record per day from Oura (activeDays),
// resting energy (Mifflin–St Jeor or the device), the 4-week measured
// maintenance, the Kalman-style learned correction (EnergyLearning.swift),
// and the goal = baseline + the food day's activity − deficit
// (EnergyGoal.swift). Checked against the fixed cases in
// ios/Fixtures/web-logic.json (GoalFixtureTests).
import Foundation

/// One device's activity on a food day.
public struct DayActivity: Sendable, Equatable {
  public struct Gym: Sendable, Equatable {
    public struct Session: Sendable, Equatable {
      public var id: String?
      public var start: String
      public var end: String
      /// The kcal counted for this session.
      public var kcal: Double
      public init(id: String?, start: String, end: String, kcal: Double) {
        self.id = id
        self.start = start
        self.end = end
        self.kcal = kcal
      }
    }
    public var kcal: Double
    public var watchKcal: Double?
    /// The device's count the log replaced (its sessions' half hours and
    /// matched stretches), so the device + gaps − this + `kcal` add up.
    public var replacedKcal: Double
    public var sessions: [Session]
    public init(kcal: Double, watchKcal: Double?, replacedKcal: Double = 0, sessions: [Session]) {
      self.kcal = kcal
      self.watchKcal = watchKcal
      self.replacedKcal = replacedKcal
      self.sessions = sessions
    }
  }

  public var day: String
  public var source: Device
  public var steps: Double?
  public var activeKcal: Double?
  /// Resting (basal) energy for the part of the day recorded.
  public var restingKcal: Double?
  /// When the numbers were last updated (Watch: last sent).
  public var asOf: String?
  /// Logged gym sessions counted from the log, and what the Watch had added.
  public var gym: Gym?
  /// How long the ring was worn and what its gaps added (`WearFill`).
  public var wear: Wear?
  /// The device's own active kcal, before the gaps, the gym and the night
  /// out (Food → Goal → Activity's parts, 2026-11-21).
  public var deviceKcal: Double?
  /// Active kcal a night out moved here (+) or away (−).
  public var nightKcal: Double

  public init(
    day: String, source: Device, steps: Double?, activeKcal: Double?, restingKcal: Double?, asOf: String?,
    gym: Gym? = nil, wear: Wear? = nil, deviceKcal: Double? = nil, nightKcal: Double = 0
  ) {
    self.day = day
    self.source = source
    self.steps = steps
    self.activeKcal = activeKcal
    self.restingKcal = restingKcal
    self.asOf = asOf
    self.gym = gym
    self.wear = wear
    self.deviceKcal = deviceKcal
    self.nightKcal = nightKcal
  }
}

/// Biological sex assigned at birth; `unspecified` = Prefer not to say.
public enum Sex: String, Sendable, Codable, CaseIterable { case female, male, intersex, unspecified }

extension Sex {
  /// A sex-specific value: the female or the male one, and for intersex or
  /// unspecified their midpoint (no validated sex-neutral equation exists,
  /// so it's an estimate). A weighted sum, so 0 and 1 give the two values
  /// exactly (bySex).
  public func pick(female: Double, male: Double) -> Double {
    let w: Double =
      switch self {
      case .female: 0
      case .male: 1
      case .intersex, .unspecified: 0.5
      }
    return female * (1 - w) + male * w
  }
}

/// What the energy model needs from the profile.
public struct ProfileBasics: Sendable, Equatable {
  public var sex: Sex?
  public var heightCm: Double?
  public var birthDate: String?
  public init(sex: Sex?, heightCm: Double?, birthDate: String?) {
    self.sex = sex
    self.heightCm = heightCm
    self.birthDate = birthDate
  }
  public var complete: Bool { sex != nil && heightCm != nil && birthDate != nil }
}

/// The 4-week maintenance measured from food logs and the trend.
public struct TdeeEstimate: Sendable, Equatable {
  public var tdee, avgIntake, deltaKg: Double
  public var spanDays, loggedDays: Int
  public var coverage: Double
  public var confidence: String
}

public enum TdeeResult: Sendable, Equatable {
  case estimate(TdeeEstimate)
  case reason(String)
  public var estimate: TdeeEstimate? { if case .estimate(let e) = self { e } else { nil } }
  public var reason: String? { if case .reason(let r) = self { r } else { nil } }
}

public struct Maintenance: Sendable, Equatable {
  public struct Resting: Sendable, Equatable {
    public var kcal: Double
    /// "profile", "oura" or "apple_watch".
    public var from: String
  }
  public struct Typical: Sendable, Equatable {
    public var kcal: Double
    public var days: Int
    public var source: Device
  }
  public var resting: Resting
  public var typicalActive: Typical?
  public var tef: Double
  public var correction: Double
  public var uncertainty: Double
  public var updates: Int
  public var kcal: Double
  public var measured: TdeeResult
  public var recentDays: [(day: String, kcal: Double)]
  /// Maintenance with no activity at all: resting, its digestion and the
  /// learned part (Insights' big number, 2026-11-18).
  public var withoutActivity: Double = 0
  /// Digestion follows what's eaten (2026-11-18), not 10 % of the burn (the
  /// fixtures' older rule).
  public var digestionFromEaten = false
  /// Before anything is learned: about how many more weeks of food and
  /// weight logging the first 4-week check needs (nil once learned).
  public var weeksToLearn: Int?

  /// The Learned row in Insights and Food → Goal (0 before anything is
  /// learned). With digestion from what's eaten the number without activity
  /// is (resting + learned) ÷ 0,9, so the learned row carries its own
  /// digestion too (audit 2026-12-06, answer 3b).
  public var learnedRow: Double {
    updates > 0 ? jsRound(digestionFromEaten ? Energy.withTef(correction) : correction) : 0
  }
  /// The Resting row: the number without activity, less the learned row.
  public var restingRow: Double { jsRound(withoutActivity) - learnedRow }

  public static func == (a: Maintenance, b: Maintenance) -> Bool {
    a.resting == b.resting && a.typicalActive == b.typicalActive && a.tef == b.tef && a.correction == b.correction
      && a.uncertainty == b.uncertainty && a.updates == b.updates && a.kcal == b.kcal && a.measured == b.measured
      && a.recentDays.map(\.day) == b.recentDays.map(\.day) && a.recentDays.map(\.kcal) == b.recentDays.map(\.kcal)
      && a.withoutActivity == b.withoutActivity && a.digestionFromEaten == b.digestionFromEaten
      && a.weeksToLearn == b.weeksToLearn
  }
}

public enum GoalModel: Sendable, Equatable {
  /// `ofGoal`: digestion is of the goal itself, what you'd eat
  /// (2026-11-18); false: 10 % of the burn (the fixtures' older rule).
  case maintenance(resting: Double, correction: Double, deficit: Double, ofGoal: Bool = false)
  case fixed(dailyKcal: Double)
}

public struct DayGoal: Sendable, Equatable {
  public var baseline, activity, deficit, total: Double
}

/// The goal as seen on a food day, for daily_goals.
public struct GoalSnapshot: Sendable, Equatable, Codable {
  public var day: String
  public var kind: String
  public var total_kcal: Double
  public var baseline_kcal: Double
  public var resting_kcal: Double?
  public var resting_from: String?
  public var digestion_kcal: Double?
  public var adjustment_kcal: Double?
  public var activity_kcal: Double
  public var activity_source: String?
  public var deficit_kcal: Double
  public var protein_g: Double?

  public func encode(to encoder: Encoder) throws {
    // Every key, nulls too (the upsert writes named columns).
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(day, forKey: .day)
    try c.encode(kind, forKey: .kind)
    try c.encode(total_kcal, forKey: .total_kcal)
    try c.encode(baseline_kcal, forKey: .baseline_kcal)
    try c.encode(resting_kcal, forKey: .resting_kcal)
    try c.encode(resting_from, forKey: .resting_from)
    try c.encode(digestion_kcal, forKey: .digestion_kcal)
    try c.encode(adjustment_kcal, forKey: .adjustment_kcal)
    try c.encode(activity_kcal, forKey: .activity_kcal)
    try c.encode(activity_source, forKey: .activity_source)
    try c.encode(deficit_kcal, forKey: .deficit_kcal)
    try c.encode(protein_g, forKey: .protein_g)
  }
}

public enum Energy {
  // MARK: Sources

  /// One activity record per day: Oura's days that have activity (the
  /// Watch's daily activity isn't read since 2026-11-21).
  public static func activeDays(_ oura: [DayActivity]) -> [DayActivity] {
    var byDay: [String: DayActivity] = [:]
    for d in oura where d.activeKcal != nil || d.steps != nil { byDay[d.day] = d }
    return byDay.values.sorted { $0.day < $1.day }
  }

  // MARK: Resting energy, age

  /// Mifflin–St Jeor 1990: kcal a day per kg, per cm and per year, plus the sex term.
  public static let mifflin = (perKg: 10.0, perCm: 6.25, perYear: 5.0, female: -161.0, male: 5.0)  // science: decisions.md 2026-11-22

  public static func mifflinStJeor(sex: Sex, kg: Double, heightCm: Double, age: Double) -> Double {
    mifflin.perKg * kg + mifflin.perCm * heightCm - mifflin.perYear * age + sex.pick(female: mifflin.female, male: mifflin.male)
  }

  /// Whole years on `today`.
  public static func ageOn(_ birthDate: String, _ today: String) -> Int {
    let b = birthDate.split(separator: "-").map { Int($0) ?? 0 }
    let t = today.split(separator: "-").map { Int($0) ?? 0 }
    return t[0] - b[0] - (t[1] < b[1] || (t[1] == b[1] && t[2] < b[2]) ? 1 : 0)
  }

  /// The resting average's complete days, and the fewest it needs.
  public static let restingDays = 7  // science: decisions.md 2026-11-22
  public static let minRestingDays = 3  // science: decisions.md 2026-11-22

  /// Average full-day resting energy over the last `n` complete days that have it.
  public static func restingFullDay(_ activity: [DayActivity], today: String, n: Int = restingDays)
    -> (kcal: Double, days: Int, source: Device)?
  {
    let done = Array(activity.filter { $0.day < today && ($0.restingKcal ?? 0) > 0 }.suffix(n))
    if done.count < minRestingDays { return nil }
    // Most days wins; a tie keeps the first device seen (Map insertion order).
    var counts: [(Device, Int)] = []
    for d in done {
      if let i = counts.firstIndex(where: { $0.0 == d.source }) { counts[i].1 += 1 } else { counts.append((d.source, 1)) }
    }
    var best = counts[0]
    for c in counts.dropFirst() where c.1 > best.1 { best = c }
    return (Stats.mean(done.map { $0.restingKcal! })!, done.count, best.0)
  }

  // MARK: Measured maintenance (estimateTdee)

  public static let kcalPerKg = 7700.0  // science: decisions.md 2026-11-21

  /// What the measured maintenance needs, and its confidence label.
  public enum Tdee {
    /// Share of the window's days with food logged.
    public static let minCoverage = 0.7  // science: decisions.md 2026-11-22
    /// Days between the first and last trend weight.
    public static let minSpanDays = 10  // science: decisions.md 2026-11-22
    public static let good = (coverage: 0.85, spanDays: 21)  // science: decisions.md 2026-11-22
    public static let okCoverage = 0.75  // science: decisions.md 2026-11-22
  }

  public static func estimateTdee(intakeByDay: [String: Double], trend: [TrendPoint], to: String, days n: Int = Energy.windowDays) -> TdeeResult {
    let from = FoodDay.addDays(to, -(n - 1))
    var intakes: [Double] = []
    for i in 0..<n { if let v = intakeByDay[FoodDay.addDays(from, i)] { intakes.append(v) } }
    let coverage = Double(intakes.count) / Double(n)
    if coverage < Tdee.minCoverage {
      return .reason("Log food on more days (\(intakes.count)/\(n) logged; need \(Format.metric(Tdee.minCoverage * 100)) %)")
    }
    guard let start = WeightTrend.on(trend, from), let end = WeightTrend.on(trend, to), start.date != end.date else {
      return .reason("Needs weigh-ins across the window")
    }
    let span = WeightTrend.daysBetween(start.date, end.date)
    if span < Tdee.minSpanDays { return .reason("Needs weigh-ins spread over at least \(Tdee.minSpanDays) days") }
    let avg = Stats.mean(intakes)!
    let delta = end.trend - start.trend
    let tdee = avg - delta * kcalPerKg / Double(span)
    let confidence =
      coverage >= Tdee.good.coverage && span >= Tdee.good.spanDays ? "good" : coverage >= Tdee.okCoverage ? "ok" : "low"
    return .estimate(
      TdeeEstimate(
        tdee: tdee, avgIntake: avg, deltaKg: delta, spanDays: span, loggedDays: intakes.count, coverage: coverage,
        confidence: confidence))
  }

  // MARK: Energy balance

  public static func energyBalance(_ days: [(day: String, eaten: Double?, burned: Double?)])
    -> (days: Int, eaten: Double, burned: Double, net: Double, kgPerWeek: Double)?
  {
    let both = days.compactMap { d -> (Double, Double)? in
      guard let e = d.eaten, let b = d.burned else { return nil }
      return (e, b)
    }
    if both.isEmpty { return nil }
    let eaten = Stats.mean(both.map(\.0))!
    let burned = Stats.mean(both.map(\.1))!
    return (both.count, eaten, burned, eaten - burned, (eaten - burned) * 7 / kcalPerKg)
  }
}
