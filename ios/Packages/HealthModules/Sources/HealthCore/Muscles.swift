// Muscles an exercise trains: one primary muscle
// (a direct set = 1 set) and secondary ones (1, ¾, ½ or ¼ of a set each, ½
// unless the list or the user says otherwise; 1 only when the user sets it),
// guessed from the name until set by hand; and the weekly hard sets per
// muscle. Muscles are strings, as stored.
import Foundation

public struct ExerciseMuscles: Sendable, Equatable, Codable, Hashable {
  public var primary: String
  public var secondary: [String]
  /// A secondary muscle's share of a set when it isn't ½ (only those, so
  /// two lists that count the same are equal).
  public var shares: [String: Double]

  /// The muscles a set counts whole for: the primary first, then the
  /// secondary ones with a full share, in the order they were picked.
  public var full: [String] { [primary] + secondary.filter { share($0) == Muscles.fullShare } }

  public init(primary: String, secondary: [String], shares: [String: Double] = [:]) {
    self.primary = primary
    self.secondary = secondary
    self.shares = shares.filter { secondary.contains($0.key) && $0.value != Muscles.indirectShare }
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      primary: try c.decode(String.self, forKey: .primary), secondary: try c.decode([String].self, forKey: .secondary),
      shares: try c.decodeIfPresent([String: Double].self, forKey: .shares) ?? [:])
  }

  /// The muscle's share of each set: 1, ¾, ½ or ¼.
  public func share(_ muscle: String) -> Double { shares[muscle] ?? Muscles.indirectShare }

  /// The "Muscles trained (1 set each)" chip tapped: off when on (the
  /// primary's place goes to the next full muscle; the last one stays on),
  /// else on, moved out of a partial group if it was in one.
  public func togglingFull(_ m: String) -> ExerciseMuscles {
    var shares = shares
    if full.contains(m) {
      guard full.count > 1 else { return self }
      if m == primary {
        let next = full[1]
        shares[next] = nil
        return ExerciseMuscles(primary: next, secondary: secondary.filter { $0 != next }, shares: shares)
      }
      shares[m] = nil
      return ExerciseMuscles(primary: primary, secondary: secondary.filter { $0 != m }, shares: shares)
    }
    shares[m] = Muscles.fullShare
    return ExerciseMuscles(primary: primary, secondary: secondary.contains(m) ? secondary : secondary + [m], shares: shares)
  }

  /// A partial group's chip tapped (¾, ½ or ¼): off when on in this group,
  /// else on here, moved from another group if it was in one.
  public func toggling(_ m: String, share step: Double) -> ExerciseMuscles {
    var shares = shares
    if secondary.contains(m) && share(m) == step {
      shares[m] = nil
      return ExerciseMuscles(primary: primary, secondary: secondary.filter { $0 != m }, shares: shares)
    }
    shares[m] = step
    return ExerciseMuscles(primary: primary, secondary: secondary.contains(m) ? secondary : secondary + [m], shares: shares)
  }
}

public enum Muscles {
  public static let all = [
    "Chest", "Back", "Front delts", "Side delts", "Rear delts", "Biceps", "Triceps", "Forearms", "Quads",
    "Hamstrings", "Glutes", "Calves", "Abs",
  ]

  /// A set's credit to a muscle it trains indirectly, unless its exercise
  /// says otherwise.
  public static let indirectShare = 0.5  // science: decisions.md 2026-11-24

  /// The shares a muscle worked indirectly can have, largest first (¼
  /// steps; nothing has tested shares other than ½, Pelland 2026).
  public static let shareSteps = [0.75, 0.5, 0.25]  // science: decisions.md 2026-11-24

  /// A second muscle the user says a set trains fully gets the primary's
  /// own credit, 1 set: not a measured share but what a direct set already
  /// counts, so it has no study behind it and no science mark (2026-11-26).
  public static let fullShare = 1.0

  /// "1", "¾", "½", "¼".
  public static func fraction(_ share: Double) -> String {
    share == fullShare ? "1" : share == 0.75 ? "¾" : share == 0.25 ? "¼" : "½"
  }

  public static func isMuscle(_ m: String) -> Bool { all.contains(m) }

  /// Name rules, first match wins.
  nonisolated(unsafe) private static let rules: [(Regex<AnyRegexOutput>, String, [String])] = [
    // Abs only from these names (2026-11-26): nothing else credits them.
    ("crunch| sit ?-?up|(leg|knee) raise|roll ?-?out|plank|russian twist", "Abs", []),
    ("calf", "Calves", []),
    ("reverse curl", "Forearms", ["Biceps"]),
    ("wrist|farmer|gripper|hand grip|forearm|carry|dead hang", "Forearms", []),
    ("leg curl|hamstring curl|nordic", "Hamstrings", []),
    ("glute.?ham|ghr", "Hamstrings", ["Glutes"]),
    ("romanian|rdl|stiff|good morning", "Hamstrings", ["Glutes", "Forearms"]),
    ("deadlift", "Glutes", ["Hamstrings", "Quads", "Back", "Forearms"]),
    ("hip thrust|glute|bridge|back extension|hyperextension|abduct", "Glutes", ["Hamstrings"]),
    ("leg extension", "Quads", []),
    ("squat|leg press|lunge|hack|step ?up|split", "Quads", ["Glutes"]),
    ("close.?grip (bench|press)|tricep.? dip", "Triceps", ["Chest", "Front delts"]),
    ("tricep|pushdown|push down|skull|french press|jm press|kickback|overhead extension", "Triceps", []),
    ("dip", "Chest", ["Triceps", "Front delts"]),
    ("rear delt|reverse fly|reverse pec|face pull", "Rear delts", ["Back"]),
    ("fly|flye|pec deck|crossover", "Chest", ["Front delts"]),
    ("bench|chest press|push ?up|floor press", "Chest", ["Triceps", "Front delts"]),
    ("lateral raise|side raise", "Side delts", []),
    ("upright row", "Side delts", ["Back"]),
    ("overhead press|shoulder press|military|arnold|push press|ohp", "Front delts", ["Triceps", "Side delts"]),
    ("front raise", "Front delts", []),
    ("row", "Back", ["Biceps", "Rear delts", "Forearms"]),
    ("pull ?up|chin ?up|pull ?down|lat ", "Back", ["Biceps", "Forearms"]),
    ("pullover", "Back", ["Chest"]),
    ("shrug", "Back", ["Forearms"]),
    ("curl", "Biceps", ["Forearms"]),
  ].map { (try! Regex($0.0), $0.1, $0.2) }

  /// Best guess from the name (unknown names count as Back, editable).
  public static func guess(_ name: String) -> ExerciseMuscles {
    let n = " \(name.lowercased()) "
    for (re, primary, secondary) in rules where n.contains(re) {
      return ExerciseMuscles(primary: primary, secondary: secondary)
    }
    return ExerciseMuscles(primary: "Back", secondary: [])
  }

  /// Pre-split groups and the muscles they can map to (first = default).
  private static let legacy: [String: [String]] = [
    "Arms": ["Biceps", "Triceps", "Forearms"],
    "Legs": ["Quads", "Glutes", "Hamstrings", "Calves"],
    "Shoulders": ["Front delts", "Side delts", "Rear delts"],
  ]

  /// An exercise's muscles as stored: the primary group and, once set by
  /// hand, the secondary list (nil = guessed from the name) and shares
  /// (nil = the built-in list's for its name, else ½ each).
  public static func of(name: String, muscleGroup: String, secondary: [String]?, shares: [String: Double]? = nil)
    -> ExerciseMuscles
  {
    let m = listed(name: name, muscleGroup: muscleGroup, secondary: secondary)
    guard let own = shares ?? ExerciseCatalog.shares(forName: name) else { return m }
    return ExerciseMuscles(primary: m.primary, secondary: m.secondary, shares: own)
  }

  /// The primary and secondary muscles alone.
  private static func listed(name: String, muscleGroup: String, secondary: [String]?) -> ExerciseMuscles {
    // The guess (a run of regexes) only when something needs it: a muscle
    // group and a set secondary list don't.
    let isGroup = isMuscle(muscleGroup)
    let g = isGroup && secondary != nil ? nil : guess(name)
    let primary: String
    if isGroup {
      primary = muscleGroup
    } else if let options = legacy[muscleGroup] {
      primary = options.contains(g!.primary) ? g!.primary : options[0]
    } else {
      primary = g!.primary
    }
    var seen = Set<String>()
    let list = (secondary?.filter(isMuscle) ?? g!.secondary).filter { seen.insert($0).inserted }
    return ExerciseMuscles(primary: primary, secondary: list.filter { $0 != primary })
  }

  /// "Chest + ½ Triceps, Front delts"; "Back + ¾ Biceps, ½ Rear delts,
  /// ¼ Forearms": the largest share first; the muscles a set counts whole
  /// for before the +: "Quads, Glutes + ¾ Hamstrings".
  public static func text(_ m: ExerciseMuscles) -> String {
    let whole = m.full.joined(separator: ", ")
    let groups = shareSteps.compactMap { step -> String? in
      let named = m.secondary.filter { m.share($0) == step }
      return named.isEmpty ? nil : "\(fraction(step)) \(named.joined(separator: ", "))"
    }
    return groups.isEmpty ? whole : "\(whole) + \(groups.joined(separator: ", "))"
  }

  /// 1 set for the primary muscle, each secondary's share for the others.
  public static func credits(_ m: ExerciseMuscles) -> [(muscle: String, sets: Double)] {
    [(m.primary, 1)] + m.secondary.map { ($0, m.share($0)) }
  }
}

/// A set tagged with its exercise's muscles and session date.
public struct TaggedSet: Sendable, Equatable {
  public let muscles: ExerciseMuscles
  public let isWarmup: Bool
  public let date: Date
  public init(muscles: ExerciseMuscles, isWarmup: Bool, date: Date) {
    self.muscles = muscles
    self.isWarmup = isWarmup
    self.date = date
  }
}

public struct MuscleLoad: Sendable, Equatable, Codable {
  public enum Status: String, Sendable, Codable { case low, ok, high }
  public let group: String
  /// Hard sets in the last 7 days: direct + ½ per indirect.
  public let thisWeek: Double
  public let direct: Double
  /// Average per week over the last 4 weeks.
  public let avg4w: Double
  public let status: Status
  /// Whole sets to add this week to reach 10.
  public let toAdd: Double
}

extension Muscles {
  /// ≥ 10 hard sets a week per muscle; above 20 isn't a warning (Pelland 2026).
  public static let hardSetBand = (low: 10.0, high: 20.0)  // science: decisions.md 2026-11-21

  public static func load(_ sets: [TaggedSet], groups: [String] = all, refDate: Date = Date()) -> [MuscleLoad] {
    let ref = epochMs(refDate)
    var week: [String: Double] = [:]
    var direct: [String: Double] = [:]
    var four: [String: Double] = [:]
    for s in sets where !s.isWarmup {
      let age = ref - epochMs(s.date)
      if age < 0 || age >= 28 * Stats.dayMs { continue }
      for c in credits(s.muscles) {
        four[c.muscle, default: 0] += c.sets
        if age >= 7 * Stats.dayMs { continue }
        week[c.muscle, default: 0] += c.sets
        if c.sets == 1 { direct[c.muscle, default: 0] += 1 }
      }
    }
    return groups.map { g in
      let w = week[g] ?? 0
      return MuscleLoad(
        group: g, thisWeek: w, direct: direct[g] ?? 0, avg4w: (four[g] ?? 0) / 4,
        status: w < hardSetBand.low ? .low : w > hardSetBand.high ? .high : .ok,
        toAdd: max(0, (hardSetBand.low - w).rounded(.up)))
    }
  }
}

/// One muscle on Specimen's Hard sets per muscle (2026-11-12): direct + ½ per
/// indirect, over whole food days.
public struct MuscleHardSets: Sendable, Equatable {
  public let group: String
  /// Hard sets on today's food day and the 6 before it.
  public let week: HardSetCount
  /// The last 30 food days (today's included) as a weekly average: × 7/30.
  public let month: HardSetCount
}

/// Insights → Train → Training volume (2026-11-16): each muscle's hard sets
/// a week over the last 30 food days (Train's Month numbers), split by the
/// 10–20 band. Under 10 is where studies find less growth [Schoenfeld 2017];
/// over 20 still grew more, by less per set [Pelland 2026], so it's
/// "over 20", not "overtrained": no set count is known to overtrain a muscle.
public struct TrainingVolume: Sendable, Equatable {
  public struct Line: Sendable, Equatable {
    public let muscle: String
    /// Hard sets a week (30-day average).
    public let sets: Double
  }
  /// Fewest first.
  public let under: [Line]
  /// In `Muscles.all`'s order.
  public let onTrack: [Line]
  /// Most first.
  public let over: [Line]

  /// No hard set in the 30 days: nothing to report.
  public var isEmpty: Bool { (under + onTrack + over).allSatisfy { $0.sets == 0 } }

  /// Without the muscles switched off in Settings → Gym. Read `isEmpty` on
  /// the whole volume: sets only for switched-off muscles show the rest at 0
  /// (the user's choice, 2026-11-26), not "No hard sets logged".
  public func leavingOut(_ off: Set<String>) -> TrainingVolume {
    let keep = { (l: Line) in !off.contains(l.muscle) }
    return TrainingVolume(under: under.filter(keep), onTrack: onTrack.filter(keep), over: over.filter(keep))
  }
}

public struct HardSetCount: Sendable, Equatable {
  public let sets: Double
  /// The sets that trained it directly (1 each), on the same scale.
  public let direct: Double

  public init(sets: Double, direct: Double) {
    self.sets = sets
    self.direct = direct
  }

  /// Under the band's 10: the bar in the accent.
  public var isLow: Bool { sets < Muscles.hardSetBand.low }
}

extension Muscles {
  public enum HardSetSpan: Sendable, Hashable {
    case week, month
    /// Food days counted, today's included.
    public var days: Int { self == .week ? 7 : 30 }  // science: decisions.md 2026-12-07
  }

  /// Specimen's hard sets per muscle (2026-11-12, iPhone only): the same credit
  /// as `load`, but counted by food day (04:00 to
  /// 04:00, `FoodDay.foodDayKey`) instead of a rolling 7 × 24 h, so the
  /// numbers change only when the day turns or a workout is logged. Month
  /// is that muscle's sets over 30 food days × 7/30. Sets after today's food
  /// day and warm-ups don't count.
  public static func hardSets(_ sets: [TaggedSet], today: String, groups: [String] = all) -> [MuscleHardSets] {
    let weekFrom = FoodDay.addDays(today, -(HardSetSpan.week.days - 1))
    let monthFrom = FoodDay.addDays(today, -(HardSetSpan.month.days - 1))
    var week: [String: (sets: Double, direct: Double)] = [:]
    var month: [String: (sets: Double, direct: Double)] = [:]
    for s in sets where !s.isWarmup {
      // Day keys are yyyy-MM-dd, so they compare as text.
      let day = FoodDay.foodDayKey(s.date)
      if day < monthFrom || day > today { continue }
      for c in credits(s.muscles) {
        let direct = c.sets == 1 ? 1.0 : 0
        month[c.muscle, default: (0, 0)].sets += c.sets
        month[c.muscle, default: (0, 0)].direct += direct
        if day < weekFrom { continue }
        week[c.muscle, default: (0, 0)].sets += c.sets
        week[c.muscle, default: (0, 0)].direct += direct
      }
    }
    let perWeek = Double(HardSetSpan.week.days) / Double(HardSetSpan.month.days)
    return groups.map { g in
      let w = week[g] ?? (0, 0)
      let m = month[g] ?? (0, 0)
      return MuscleHardSets(
        group: g, week: HardSetCount(sets: w.sets, direct: w.direct),
        month: HardSetCount(sets: m.sets * perWeek, direct: m.direct * perWeek))
    }
  }

  /// Insights → Train → Training volume (2026-11-16).
  public static func volume(_ hardSets: [MuscleHardSets]) -> TrainingVolume {
    let lines = hardSets.map { TrainingVolume.Line(muscle: $0.group, sets: $0.month.sets) }
    return TrainingVolume(
      under: lines.filter { $0.sets < hardSetBand.low }.sorted { $0.sets < $1.sets },
      onTrack: lines.filter { $0.sets >= hardSetBand.low && $0.sets <= hardSetBand.high },
      over: lines.filter { $0.sets > hardSetBand.high }.sorted { $0.sets > $1.sets })
  }

  /// Left out of Hard sets per muscle until switched on in Settings → Gym
  /// (the user's choice, 2026-11-26; a preference, not a research number).
  public static let hardSetsOffByDefault: Set<String> = ["Abs"]

  /// The muscles switched off, from what the phone kept: nothing kept is
  /// the default; a name the app no longer has is dropped.
  public static func hardSetsOff(saved: [String]?) -> Set<String> {
    guard let saved else { return hardSetsOffByDefault }
    return Set(saved).intersection(all)
  }

  /// Hard sets per muscle without the switched-off muscles, in the same order.
  public static func shown(_ rows: [MuscleHardSets], off: Set<String>) -> [MuscleHardSets] {
    rows.filter { !off.contains($0.group) }
  }

  /// The last muscle still on can't be switched off (5a, 2026-11-26), so
  /// Hard sets per muscle always has a row.
  public static func isLastOn(_ muscle: String, off: Set<String>) -> Bool {
    !off.contains(muscle) && all.filter { !off.contains($0) } == [muscle]
  }

  /// A count as shown: at most one decimal (the user's request 2026-11-24;
  /// counted exactly, quarter sets included): "4", "4.5", "4.3", "11.7".
  public static func setsText(_ sets: Double) -> String {
    let tenths = jsRound(sets * 10)
    return Format.num(tenths / 10, tenths.truncatingRemainder(dividingBy: 10) == 0 ? 0 : 1)
  }
}
