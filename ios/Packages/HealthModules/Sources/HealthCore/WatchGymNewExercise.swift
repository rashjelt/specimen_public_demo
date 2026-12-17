// A new exercise made on the Watch (docs/watch-new-exercise-plan.md): it
// rides in the workout to the phone, which adds it to the exercises when it
// takes the workout in. Until a snapshot holds it the Watch lists it from
// its own workouts, so a second workout away from the phone reuses it.
import Foundation

/// An exercise's name rule, the same on the phone and the Watch, so the
/// phone never refuses a name the Watch let through.
public enum ExerciseName {
  public static let maxLength = 120

  /// The name trimmed; nil when empty or longer than `maxLength`.
  public static func clean(_ name: String) -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || trimmed.count > maxLength ? nil : trimmed
  }
}

/// An exercise made on the Watch, as the phone's New exercise form makes one.
public struct WatchNewExercise: Sendable, Equatable, Codable, Identifiable {
  /// Made on the Watch; the phone keeps it as the exercise's id.
  public let id: String
  public let name: String
  public let muscles: ExerciseMuscles
  public let equipment: String

  public init(id: String, name: String, muscles: ExerciseMuscles, equipment: String) {
    self.id = id
    self.name = name
    self.muscles = muscles
    self.equipment = equipment
  }

  /// The name passes the rule, the muscles and equipment are known.
  public var isValid: Bool {
    ExerciseName.clean(name) != nil && Muscles.all.contains(muscles.primary)
      && muscles.secondary.allSatisfy(Muscles.all.contains) && Equipment.all.contains(equipment)
  }

  /// As the Watch's screens read an exercise: no last time yet, the
  /// phone's default rest, the equipment's weight step.
  public var asExercise: WatchExercise {
    WatchExercise(
      id: id, name: ExerciseName.clean(name) ?? name, isDumbbell: Equipment.isDumbbell(equipment),
      incrementKg: Equipment.step(equipment), restSeconds: RestTimer.defaultSeconds, lastSets: [], lastAt: nil)
  }
}

extension WatchGym {
  /// The equipment a new exercise starts with (the phone's form preselects it).
  public static let newExerciseEquipment = "Machine"
  /// + New exercise's equipment list: the chosen one first, so it shows
  /// without scrolling (the drawings), then the phone's order.
  public static let newExerciseEquipmentOrder = [newExerciseEquipment] + Equipment.all.filter { $0 != newExerciseEquipment }

  /// + New exercise: the exercise kept in the workout and added to it as
  /// + Add exercise adds one. Unchanged when it isn't valid.
  public static func makeExercise(_ w: WatchWorkout, _ e: WatchNewExercise, at: Date) -> WatchWorkout {
    guard e.isValid else { return w }
    var n = w
    if !(n.newExercises ?? []).contains(where: { $0.id == e.id }) { n.newExercises = (n.newExercises ?? []) + [e] }
    return addExercise(n, e.id, at: at)
  }

  /// + Add exercise's tap: a made exercise no snapshot holds yet goes in
  /// with its details, so this workout alone lets the phone make it (it may
  /// arrive before the workout it was made in, or that one may be deleted);
  /// any other as + Add exercise adds it.
  public static func add(_ w: WatchWorkout, _ exerciseId: String, made: [WatchNewExercise], at: Date) -> WatchWorkout {
    if let e = made.first(where: { $0.id == exerciseId }) { return makeExercise(w, e, at: at) }
    return addExercise(w, exerciseId, at: at)
  }

  /// Both copies' made exercises, mine first, once each by id; nil when neither has one.
  static func mergedNew(_ mine: [WatchNewExercise]?, _ theirs: [WatchNewExercise]?) -> [WatchNewExercise]? {
    if mine == nil && theirs == nil { return nil }
    var out = mine ?? []
    for e in theirs ?? [] where !out.contains(where: { $0.id == e.id }) { out.append(e) }
    return out
  }

  /// The exercises made on the Watch that the snapshot doesn't hold yet,
  /// from every workout it keeps (a deleted one's never reached the phone).
  public static func madeExercises(_ workouts: [WatchWorkout], snapshot: WatchGymSnapshot?) -> [WatchNewExercise] {
    let known = Set(snapshot?.exercises.map(\.id) ?? [])
    var seen = Set<String>()
    var out: [WatchNewExercise] = []
    for w in workouts where !w.deleted {
      for e in w.newExercises ?? [] where !known.contains(e.id) && seen.insert(e.id).inserted { out.append(e) }
    }
    return out
  }

  /// + Add exercise's list: the snapshot's exercises and the made ones,
  /// in the phone picker's order (by name), without those in the workout.
  public static func addChoices(snapshot: WatchGymSnapshot?, made: [WatchNewExercise], inWorkout: [String]) -> [WatchExercise] {
    let skip = Set(inWorkout)
    return ((snapshot?.exercises ?? []) + made.map(\.asExercise))
      .filter { !skip.contains($0.id) }
      .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
  }
}

extension ExerciseMuscles {
  /// A muscle's share on the Watch's Muscles list: nil (not trained), 1 or
  /// a partial step.
  public func level(_ m: String) -> Double? {
    if full.contains(m) { return Muscles.fullShare }
    return secondary.contains(m) ? share(m) : nil
  }

  /// The Watch's Muscles row tapped: – → 1 → ¾ → ½ → ¼ → –. The last
  /// muscle at 1 stays (as the phone's chip), so a set always counts whole
  /// for one.
  public func stepping(_ m: String) -> ExerciseMuscles {
    guard Muscles.all.contains(m) else { return self }
    switch level(m) {
    case nil:
      return togglingFull(m)
    case Muscles.fullShare?:
      guard full.count > 1, let first = Muscles.shareSteps.first else { return self }
      return togglingFull(m).toggling(m, share: first)
    case let step?:
      guard let i = Muscles.shareSteps.firstIndex(of: step) else { return self }
      let next = i + 1
      return next < Muscles.shareSteps.count ? toggling(m, share: Muscles.shareSteps[next]) : toggling(m, share: step)
    }
  }
}
