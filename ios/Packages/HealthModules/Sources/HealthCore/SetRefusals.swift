// A set the phone can't save (docs/audit-save-failures-plan.md step 1,
// answers 1a and 2a): the ranges, which box is refused and why, the red
// line under an exercise's sets, what a save sends, and the question Done
// and ‹ Gym ask first. Split from SessionSets.swift to keep it short.
import Foundation

/// Why a set can't be saved, and which of its boxes shows it red.
public struct SetRefusal: Sendable, Equatable {
  public let field: WatchGym.Field
  public let message: String
  public init(field: WatchGym.Field, message: String) {
    self.field = field
    self.message = message
  }
}

/// Done or ‹ Gym with a set not saved: the question's words.
public struct LeaveQuestion: Sendable, Equatable {
  public let title: String
  public let reason: String
}

extension SessionSets {
  /// What a saved set may hold (the server's old checks, kept on the
  /// phone): out of range is refused, never clamped. RIR: `LoggedInput.rir`.
  public static let repsRange = 0...1000
  public static let maxKg = 2000.0

  /// Why `s` can't be saved, checked in the boxes' order (kg, reps, RIR);
  /// nil when it can.
  public static func refusal(_ s: SetInput) -> SetRefusal? {
    if !(s.weight_kg >= 0 && s.weight_kg <= maxKg) {
      return SetRefusal(field: .kg, message: "Weight must be between 0 and \(Format.metric(maxKg)) kg")
    }
    if !repsRange.contains(s.reps) {
      return SetRefusal(
        field: .reps,
        message: "Reps must be between \(repsRange.lowerBound) and \(Format.metric(Double(repsRange.upperBound)))")
    }
    if let e = LoggedInput.rirError(s.rir) { return SetRefusal(field: .rir, message: e) }
    return nil
  }

  /// The screen's refused rows by row id (rows without numbers are never
  /// saved, so never refused).
  public static func refusals(_ exerciseIds: [String], _ rowsByEx: [String: [SetRow]]) -> [String: SetRefusal] {
    var out: [String: SetRefusal] = [:]
    for s in toSetInputs(exerciseIds, rowsByEx) { out[s.id] = refusal(s) }
    return out
  }

  /// What a save sends and the ids it names refused (`saveSessionSets`);
  /// `dropRefused` (Leave without it): the refused rows left out instead.
  public static func toSave(_ exerciseIds: [String], _ rowsByEx: [String: [SetRow]], dropRefused: Bool)
    -> (sets: [SetInput], refused: Set<String>)
  {
    let sets = toSetInputs(exerciseIds, rowsByEx)
    let refused = Set(sets.filter { refusal($0) != nil }.map(\.id))
    return dropRefused ? (sets.filter { !refused.contains($0.id) }, []) : (sets, refused)
  }

  /// The red line under an exercise's sets, one per refused set, numbered
  /// as the rows' accessibility labels are.
  public static func refusedLines(_ rows: [SetRow], _ refused: [String: SetRefusal]) -> [String] {
    rows.enumerated().compactMap { i, r in refused[r.id].map { "Set \(i + 1) isn't saved: \($0.message)." } }
  }

  /// The leave question's reason: each refused set by exercise and number.
  public static func refusedReasons(
    _ exerciseIds: [String], _ rowsByEx: [String: [SetRow]], _ refused: [String: SetRefusal], names: [String: String]
  ) -> [String] {
    exerciseIds.flatMap { ex in
      (rowsByEx[ex] ?? []).enumerated().compactMap { i, r in
        refused[r.id].map { "\(names[ex] ?? "An exercise"), set \(i + 1): \($0.message)." }
      }
    }
  }

  /// What Done and ‹ Gym ask first: a failed last save (`unsaved`, its red
  /// line's text) wins over a refused set; nil when nothing is unsaved.
  public static func leaveQuestion(
    _ exerciseIds: [String], _ rowsByEx: [String: [SetRow]], names: [String: String], unsaved: String?
  ) -> LeaveQuestion? {
    // A failed save first: it is the bigger loss, and once it has been asked
    // Leave without it closes even if the save fails again (no trap).
    if let unsaved { return LeaveQuestion(title: "The last change isn't saved", reason: unsaved) }
    let refused = refusals(exerciseIds, rowsByEx)
    guard !refused.isEmpty else { return nil }
    let reasons = refusedReasons(exerciseIds, rowsByEx, refused, names: names)
    return LeaveQuestion(title: "A set isn't saved", reason: reasons.joined(separator: "\n"))
  }
}
