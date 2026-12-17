// The built-in exercise list (docs/train-templates-plan.md → Step 2): about
// 90 movements, each with its primary muscle, the muscles it also works and
// the equipment it is commonly done with. Picking one makes an ordinary
// exercise of the user's, named as the Strong import names them ("Bicep Curl
// (Dumbbell)"), so nothing else in Train needs to know about this list. The
// full list for checking: docs/exercise-list.md (a test keeps it in step).
// Muscles are `Muscles.all`; Abs (2026-11-26) only from the ab movements
// at the end: no other movement credits them.
import Foundation

/// The equipment an exercise is done with, as stored in `exercises.equipment`.
public enum Equipment {
  public static let all = ["Dumbbell", "Machine", "Cable", "Barbell", "EZ bar", "Smith machine", "Kettlebell", "Bodyweight"]

  /// `is_dumbbell`: the weight is per dumbbell.
  public static func isDumbbell(_ equipment: String) -> Bool { equipment == "Dumbbell" }

  /// Dumbbell movements done holding one dumbbell in both hands, by name:
  /// their logged weight is the whole load.
  static let oneDumbbellNames = ["goblet", "pullover", "overhead triceps extension"]

  /// How many times the logged weight is lifted per rep, for volume load
  /// (2026-11-24): 2 with dumbbells, as the weight is per dumbbell (one-arm
  /// movements too, their reps being per side), 1 for one held in both
  /// hands and for every other equipment.
  public static func loadFactor(equipment: String, name: String) -> Double {
    guard isDumbbell(equipment) else { return 1 }
    let n = name.lowercased()
    return oneDumbbellNames.contains { n.contains($0) } ? 1 : 2
  }

  /// The suggested weight step: dumbbells 2 kg, stacks and the Smith machine
  /// 5 kg, the rest 2.5 kg.
  public static func step(_ equipment: String) -> Double {
    switch equipment {
    case "Dumbbell": 2
    case "Machine", "Cable", "Smith machine": 5
    default: 2.5
    }
  }

  /// The name's suffix, as Strong writes it; none for bodyweight.
  public static func label(_ equipment: String) -> String? {
    switch equipment {
    case "Bodyweight": nil
    case "EZ bar": "EZ Bar"
    case "Smith machine": "Smith Machine"
    default: equipment
    }
  }
}

public struct CatalogMovement: Sendable, Equatable, Identifiable {
  public let name: String
  public let primary: String
  public let secondary: [String]
  /// A secondary muscle's share of a set when it isn't ½.
  public var shares: [String: Double] = [:]
  public let equipment: [String]
  public var id: String { name }

  public init(name: String, primary: String, secondary: [String], shares: [String: Double] = [:], equipment: [String]) {
    self.name = name
    self.primary = primary
    self.secondary = secondary
    self.shares = shares
    self.equipment = equipment
  }

  public var muscles: ExerciseMuscles { ExerciseMuscles(primary: primary, secondary: secondary, shares: shares) }

  /// The stored name with this equipment: "Bicep Curl (Dumbbell)", "Pull Up";
  /// no suffix when the name already says it ("Kettlebell Swing").
  public func name(with equipment: String) -> String {
    guard let label = Equipment.label(equipment), !name.lowercased().contains(label.lowercased()) else { return name }
    return "\(name) (\(label))"
  }
}

public enum ExerciseCatalog {
  /// Names compared without case or extra spaces.
  public static func key(_ name: String) -> String {
    name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// The movements with the variants the user doesn't have yet (by name),
  /// matching the search (`matches`); a movement the user has in every
  /// variant is left out.
  public static func missing(owned: [String], query: String = "") -> [(movement: CatalogMovement, equipment: [String])] {
    let have = Set(owned.map(key))
    let q = key(query)
    return movements.compactMap { m in
      let left = m.equipment.filter { !have.contains(key(m.name(with: $0))) }
      guard !left.isEmpty, matches(name: m.name, primary: m.primary, query: q) else { return nil }
      return (m, left)
    }
  }

  /// The name when the equipment changes: "Bicep Curl (Dumbbell)" → Cable
  /// is "Bicep Curl (Cable)", → Bodyweight "Bicep Curl". A name without the
  /// old equipment's suffix (any bodyweight one too) stays as it is.
  public static func renamed(_ name: String, from old: String, to new: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let label = Equipment.label(old), trimmed.lowercased().hasSuffix("(\(label.lowercased()))") else { return name }
    let base = String(trimmed.dropLast(label.count + 2)).trimmingCharacters(in: .whitespaces)
    return CatalogMovement(name: base, primary: "", secondary: [], equipment: []).name(with: new)
  }

  /// The name without its last "(…)" (2026-11-26, the delete question's
  /// title, "Delete Bicep Curl"): "Bicep Curl (Dumbbell)" is "Bicep Curl",
  /// "Pull Up (Assisted)" "Pull Up". Any bracket goes, not only a listed
  /// equipment, since your own and imported names write theirs freely and
  /// a long title ran off the screen (user's ask). A name that is only
  /// brackets stays whole.
  public static func withoutBrackets(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") else { return trimmed }
    let base = trimmed[..<open].trimmingCharacters(in: .whitespaces)
    return base.isEmpty ? trimmed : base
  }

  /// The search (2026-11-12): only the name and the main muscle, for the
  /// user's own exercises and the list alike; an empty search matches all.
  public static func matches(name: String, primary: String, query: String) -> Bool {
    let q = key(query)
    return q.isEmpty || key(name).contains(q) || key(primary).contains(q)
  }

  private static func m(
    _ name: String, _ primary: String, _ secondary: [String], _ equipment: [String], shares: [String: Double] = [:]
  ) -> CatalogMovement {
    CatalogMovement(name: name, primary: primary, secondary: secondary, shares: shares, equipment: equipment)
  }

  /// The list's shares for an exercise of this stored name ("Lat Pulldown
  /// (Cable)", "Pull Up"), nil when the name isn't one of its variants.
  public static func shares(forName name: String) -> [String: Double]? {
    byName[key(name)]?.shares
  }

  private static let byName: [String: CatalogMovement] = Dictionary(
    movements.flatMap { m in m.equipment.map { (key(m.name(with: $0)), m) } }, uniquingKeysWith: { a, _ in a })

  // Shares other than ½ (2026-11-24, the evidence option you chose; ½
  // elsewhere, `Muscles.indirectShare`).
  /// Pulldowns and pull-ups, every grip: a wide overhand pulldown grew the
  /// elbow flexors about as much as curls (Gentil 2015); grip didn't
  /// change biceps activity in pulldowns (Lusk 2010).
  public static let pullBiceps = 0.75  // science: decisions.md 2026-11-24
  /// Back squats grew the glutes as much as hip thrusts (Plotkin 2023) and
  /// clearly (Kubo 2019).
  public static let squatGlutes = 0.75  // science: decisions.md 2026-11-24
  /// Forearms only holding the bar (pulls, rows, deadlifts, shrugs): no
  /// study; a judgement.
  public static let gripForearms = 0.25  // science: decisions.md 2026-11-24

  private static let push = ["Triceps", "Front delts"]
  private static let pull = ["Biceps", "Rear delts"]
  /// Pulldowns and pull-ups.
  private static let vertical = ["Biceps", "Forearms"]
  private static let verticalShares = ["Biceps": pullBiceps, "Forearms": gripForearms]
  private static let grip = ["Forearms": gripForearms]

  public static let movements: [CatalogMovement] = [
    // Chest
    m("Bench Press", "Chest", push, ["Barbell", "Dumbbell", "Smith machine", "Machine"]),
    m("Incline Bench Press", "Chest", ["Front delts", "Triceps"], ["Barbell", "Dumbbell", "Smith machine", "Machine"]),
    m("Decline Bench Press", "Chest", ["Triceps"], ["Barbell", "Dumbbell", "Smith machine"]),
    m("Chest Press", "Chest", push, ["Machine"]),
    m("Floor Press", "Chest", ["Triceps"], ["Barbell", "Dumbbell"]),
    m("Chest Fly", "Chest", ["Front delts"], ["Dumbbell", "Cable", "Machine"]),
    m("Incline Chest Fly", "Chest", ["Front delts"], ["Dumbbell", "Cable"]),
    m("Cable Crossover", "Chest", ["Front delts"], ["Cable"]),
    m("Push Up", "Chest", push, ["Bodyweight"]),
    m("Chest Dip", "Chest", push, ["Bodyweight", "Machine"]),
    m("Pullover", "Back", ["Chest"], ["Dumbbell", "Cable"]),
    // Back
    m("Pull Up", "Back", vertical, ["Bodyweight", "Machine"], shares: verticalShares),
    m("Wide Grip Pull Up", "Back", vertical, ["Bodyweight", "Machine"], shares: verticalShares),
    m("Neutral Grip Pull Up", "Back", vertical, ["Bodyweight", "Machine"], shares: verticalShares),
    m("Chin Up", "Back", vertical, ["Bodyweight", "Machine"], shares: verticalShares),
    m("Lat Pulldown", "Back", vertical, ["Cable", "Machine"], shares: verticalShares),
    m("Wide Grip Lat Pulldown", "Back", vertical, ["Cable", "Machine"], shares: verticalShares),
    m("Close Grip Lat Pulldown", "Back", vertical, ["Cable"], shares: verticalShares),
    m("Neutral Grip Lat Pulldown", "Back", vertical, ["Cable", "Machine"], shares: verticalShares),
    m("Underhand Lat Pulldown", "Back", vertical, ["Cable", "Machine"], shares: verticalShares),
    m("Single Arm Lat Pulldown", "Back", vertical, ["Cable"], shares: verticalShares),
    m("Straight Arm Pulldown", "Back", ["Forearms"], ["Cable"], shares: grip),
    m("Bent Over Row", "Back", pull + ["Forearms"], ["Barbell", "Dumbbell"], shares: grip),
    m("Underhand Bent Over Row", "Back", pull + ["Forearms"], ["Barbell"], shares: grip),
    m("Pendlay Row", "Back", pull + ["Forearms"], ["Barbell"], shares: grip),
    m("One Arm Row", "Back", pull + ["Forearms"], ["Dumbbell", "Cable", "Kettlebell"], shares: grip),
    m("Seated Row", "Back", pull + ["Forearms"], ["Cable", "Machine"], shares: grip),
    m("Wide Grip Seated Row", "Back", pull + ["Forearms"], ["Cable", "Machine"], shares: grip),
    m("T Bar Row", "Back", pull + ["Forearms"], ["Barbell", "Machine"], shares: grip),
    m("Chest Supported Row", "Back", pull + ["Forearms"], ["Dumbbell", "Machine"], shares: grip),
    m("Inverted Row", "Back", pull + ["Forearms"], ["Bodyweight", "Smith machine"], shares: grip),
    m("Shrug", "Back", ["Forearms"], ["Barbell", "Dumbbell", "Smith machine", "Machine"], shares: grip),
    m("Rack Pull", "Back", ["Glutes", "Hamstrings", "Forearms"], ["Barbell"], shares: grip),
    // Shoulders
    m("Overhead Press", "Front delts", ["Triceps", "Side delts"], ["Barbell", "Dumbbell", "Smith machine", "Kettlebell"]),
    m("Seated Shoulder Press", "Front delts", ["Triceps", "Side delts"], ["Dumbbell", "Machine"]),
    m("Arnold Press", "Front delts", ["Side delts", "Triceps"], ["Dumbbell"]),
    m("Push Press", "Front delts", ["Triceps", "Quads"], ["Barbell", "Dumbbell"]),
    m("Landmine Press", "Front delts", ["Chest", "Triceps"], ["Barbell"]),
    m("Front Raise", "Front delts", [], ["Dumbbell", "Cable", "Barbell"]),
    m("Lateral Raise", "Side delts", [], ["Dumbbell", "Cable", "Machine"]),
    m("Upright Row", "Side delts", ["Back", "Forearms"], ["Barbell", "Dumbbell", "Cable", "EZ bar"], shares: grip),
    m("Reverse Fly", "Rear delts", ["Back"], ["Dumbbell", "Cable", "Machine"]),
    m("Face Pull", "Rear delts", ["Back"], ["Cable"]),
    m("Rear Delt Row", "Rear delts", ["Back", "Biceps", "Forearms"], ["Dumbbell", "Cable"], shares: grip),
    // Biceps
    m("Bicep Curl", "Biceps", ["Forearms"], ["Dumbbell", "Barbell", "EZ bar", "Cable", "Machine"]),
    m("Hammer Curl", "Biceps", ["Forearms"], ["Dumbbell", "Cable"]),
    m("Preacher Curl", "Biceps", [], ["Dumbbell", "Barbell", "EZ bar", "Machine"]),
    m("Incline Curl", "Biceps", [], ["Dumbbell"]),
    m("Concentration Curl", "Biceps", [], ["Dumbbell"]),
    m("Spider Curl", "Biceps", [], ["Dumbbell", "EZ bar"]),
    m("Bayesian Curl", "Biceps", [], ["Cable"]),
    // Triceps
    m("Triceps Pushdown", "Triceps", [], ["Cable"]),
    m("Rope Triceps Pushdown", "Triceps", [], ["Cable"]),
    m("Reverse Grip Triceps Pushdown", "Triceps", [], ["Cable"]),
    m("Overhead Triceps Extension", "Triceps", [], ["Dumbbell", "Cable", "EZ bar"]),
    m("Skullcrusher", "Triceps", [], ["EZ bar", "Barbell", "Dumbbell"]),
    m("Close Grip Bench Press", "Triceps", ["Chest", "Front delts"], ["Barbell", "Smith machine"]),
    m("Triceps Dip", "Triceps", ["Chest", "Front delts"], ["Bodyweight", "Machine"]),
    m("Diamond Push Up", "Triceps", ["Chest", "Front delts"], ["Bodyweight"]),
    m("Triceps Kickback", "Triceps", [], ["Dumbbell", "Cable"]),
    // Forearms
    m("Reverse Curl", "Forearms", ["Biceps"], ["Barbell", "EZ bar", "Dumbbell", "Cable"]),
    m("Wrist Curl", "Forearms", [], ["Barbell", "Dumbbell", "Cable"]),
    m("Reverse Wrist Curl", "Forearms", [], ["Barbell", "Dumbbell"]),
    m("Farmer's Carry", "Forearms", ["Back"], ["Dumbbell", "Kettlebell"]),
    m("Dead Hang", "Forearms", ["Back"], ["Bodyweight"]),
    // Quads
    m("Squat", "Quads", ["Glutes"], ["Barbell", "Smith machine", "Dumbbell"], shares: ["Glutes": squatGlutes]),
    m("Front Squat", "Quads", ["Glutes"], ["Barbell", "Smith machine"]),
    m("Goblet Squat", "Quads", ["Glutes"], ["Dumbbell", "Kettlebell"]),
    m("Hack Squat", "Quads", ["Glutes"], ["Machine", "Barbell"]),
    m("Pendulum Squat", "Quads", ["Glutes"], ["Machine"]),
    m("Leg Press", "Quads", ["Glutes"], ["Machine"]),
    m("Seated Leg Press", "Quads", ["Glutes"], ["Machine"]),
    m("Leg Extension", "Quads", [], ["Machine"]),
    m("Bulgarian Split Squat", "Quads", ["Glutes"], ["Dumbbell", "Barbell", "Smith machine", "Bodyweight"]),
    m("Lunge", "Quads", ["Glutes"], ["Dumbbell", "Barbell", "Bodyweight"]),
    m("Reverse Lunge", "Quads", ["Glutes"], ["Dumbbell", "Barbell", "Bodyweight"]),
    m("Walking Lunge", "Quads", ["Glutes"], ["Dumbbell", "Bodyweight"]),
    m("Step Up", "Quads", ["Glutes"], ["Dumbbell", "Bodyweight"]),
    m("Thruster", "Quads", ["Front delts", "Glutes", "Triceps"], ["Barbell", "Dumbbell", "Kettlebell"]),
    // Hamstrings
    m("Romanian Deadlift", "Hamstrings", ["Glutes", "Forearms"], ["Barbell", "Dumbbell", "Smith machine"], shares: grip),
    m("Single Leg Romanian Deadlift", "Hamstrings", ["Glutes", "Forearms"], ["Dumbbell", "Kettlebell"], shares: grip),
    m("Stiff Leg Deadlift", "Hamstrings", ["Glutes", "Forearms"], ["Barbell", "Dumbbell"], shares: grip),
    m("Good Morning", "Hamstrings", ["Glutes", "Back"], ["Barbell", "Smith machine"]),
    m("Lying Leg Curl", "Hamstrings", [], ["Machine"]),
    m("Seated Leg Curl", "Hamstrings", [], ["Machine"]),
    m("Standing Leg Curl", "Hamstrings", [], ["Machine", "Cable"]),
    m("Nordic Curl", "Hamstrings", [], ["Bodyweight"]),
    m("Glute Ham Raise", "Hamstrings", ["Glutes"], ["Bodyweight"]),
    // Glutes
    m("Deadlift", "Glutes", ["Hamstrings", "Quads", "Back", "Forearms"], ["Barbell", "Dumbbell", "Kettlebell"], shares: grip),
    m("Sumo Deadlift", "Glutes", ["Quads", "Hamstrings", "Back", "Forearms"], ["Barbell"], shares: grip),
    m("Hip Thrust", "Glutes", ["Hamstrings"], ["Barbell", "Machine", "Smith machine", "Bodyweight"]),
    m("Glute Bridge", "Glutes", ["Hamstrings"], ["Barbell", "Bodyweight"]),
    m("Kettlebell Swing", "Glutes", ["Hamstrings"], ["Kettlebell"]),
    m("Back Extension", "Glutes", ["Hamstrings"], ["Bodyweight", "Machine"]),
    m("Glute Kickback", "Glutes", ["Hamstrings"], ["Cable", "Machine"]),
    m("Hip Abduction", "Glutes", [], ["Machine", "Cable"]),
    // Calves
    m("Standing Calf Raise", "Calves", [], ["Machine", "Smith machine", "Dumbbell", "Bodyweight"]),
    m("Seated Calf Raise", "Calves", [], ["Machine"]),
    m("Single Leg Calf Raise", "Calves", [], ["Dumbbell", "Bodyweight"]),
    m("Calf Press", "Calves", [], ["Machine"]),
    // Abs
    m("Crunch", "Abs", [], ["Bodyweight", "Cable", "Machine"]),
    m("Hanging Leg Raise", "Abs", [], ["Bodyweight"]),
    m("Ab Wheel Rollout", "Abs", [], ["Bodyweight"]),
  ]
}
