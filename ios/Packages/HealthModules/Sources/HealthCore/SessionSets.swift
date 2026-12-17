// The workout screen's rows and rest timer
// (toSetInputs too): last time's numbers as placeholders, ✓ that fills from them
// (and last time's RIR, else 2), the workout's own exercise list, and the rows as the server
// stores them. Checked by FixtureTests. Newer:
// reordering a workout and carrying the order to its template (2026-11-12);
// a set last time didn't have shows the set above (`hints`, 2026-11-26).
import Foundation

/// One set row as typed.
public struct SetRow: Sendable, Equatable, Codable {
  public var reps: String
  /// The kg box as shown. Once it shows anything other than `savedKg`
  /// rounded, the saved kilos go, so a weight typed back is saved as typed.
  public var weight: String {
    didSet { if let s = savedKg, weight.trimmingCharacters(in: .whitespacesAndNewlines) != SessionSets.rowWeightText(s) { savedKg = nil } }
  }
  public var isWarmup: Bool
  public var rir: String
  public var done: Bool
  /// When ✓ was tapped (nil: not done, or done before Phase 14).
  public var doneAt: String?
  /// The row's id on the server (sets.id): the phone always sends it, so an
  /// unchanged set keeps its row. Not in the fixtures' rows.
  public var id: String
  /// The saved weight behind `weight`, which shows it rounded (`setKg`,
  /// `kg`; 2026-12-08). Optional, so a Watch on an older build still reads
  /// the rows.
  public var savedKg: Double?

  public init(
    reps: String = "", weight: String = "", isWarmup: Bool = false, rir: String = "", done: Bool = false,
    doneAt: String? = nil, id: String = UUID().uuidString.lowercased()
  ) {
    self.reps = reps
    self.weight = weight
    self.isWarmup = isWarmup
    self.rir = rir
    self.done = done
    self.doneAt = doneAt
    self.id = id
  }

  /// A saved set: its weight shown rounded and kept in full.
  public init(reps: String, kg: Double, isWarmup: Bool, rir: String, done: Bool, doneAt: String?, id: String) {
    self.init(reps: reps, isWarmup: isWarmup, rir: rir, done: done, doneAt: doneAt, id: id)
    setKg(kg)
  }

  /// The same row without its id, for comparing with the fixtures.
  public func sameValues(_ o: SetRow) -> Bool {
    reps == o.reps && weight == o.weight && isWarmup == o.isWarmup && rir == o.rir && done == o.done && doneAt == o.doneAt
  }
}

/// A set from the previous session of the same exercise.
public struct LastSet: Sendable, Equatable, Codable {
  public let reps: Double
  public let weightKg: Double
  /// Its RIR; nil when none was logged.
  public let rir: Int?
  public init(reps: Double, weightKg: Double, rir: Int? = nil) {
    self.reps = reps
    self.weightKg = weightKg
    self.rir = rir
  }
}

/// A working set's grey numbers (2026-11-26, answer 3a): what its fields
/// show faintly and ✓ fills in. A number is nil where there is none (a
/// first-time exercise's first set, a set under one with only reps typed).
public struct SetHint: Sendable, Equatable {
  public var weightKg: Double?
  public var reps: Double?
  /// Last time's RIR for this set, else 2 (`rirHint`): never the set above's.
  public var rir: Int

  public init(weightKg: Double?, reps: Double?, rir: Int) {
    self.weightKg = weightKg
    self.reps = reps
    self.rir = rir
  }

  /// Last time's set as it was.
  public init(_ last: LastSet) {
    self.init(weightKg: last.weightKg, reps: last.reps, rir: SessionSets.rirHint(last))
  }

  /// ✓ has something to fill.
  public var hasNumbers: Bool { weightKg != nil || reps != nil }
}

/// A set as save_session_sets takes it,
/// with the phone's row id.
public struct SetInput: Sendable, Equatable, Codable {
  public let id: String
  public let exercise_id: String
  public let position: Int
  public let reps: Int
  public let weight_kg: Double
  public let is_warmup: Bool
  public let rir: Int?
  public let done_at: String?

  public init(
    id: String, exercise_id: String, position: Int, reps: Int, weight_kg: Double, is_warmup: Bool, rir: Int?, done_at: String?
  ) {
    self.id = id
    self.exercise_id = exercise_id
    self.position = position
    self.reps = reps
    self.weight_kg = weight_kg
    self.is_warmup = is_warmup
    self.rir = rir
    self.done_at = done_at
  }
}

public enum SessionSets {
  /// RIR shown faintly and filled in by ✓ when last time had none (2026-11-07):
  /// a prefill you see and confirm, so apart from `Strength.assumedRir`, the
  /// silent assumption for a set saved without one.
  public static let defaultRir = 2
  // A set the phone can't save (its ranges, refusal and leave question): SetRefusals.swift.

  /// The RIR an empty working set shows faintly and ✓ fills in: last time's
  /// for that set, else 2 (2026-11-10).
  public static func rirHint(_ last: LastSet?) -> Int { last?.rir ?? defaultRir }

  public static func emptyRow() -> SetRow { SetRow() }

  /// Last time's set for working set number `i`: the same one, or the last
  /// when last time had fewer; nil with no history.
  public static func lastTimeFor(_ prev: [LastSet], _ i: Int) -> LastSet? {
    prev.isEmpty ? nil : prev[min(i, prev.count - 1)]
  }

  /// A weight as a grey number shows it: up to 2 decimals, comma ("22,5");
  /// ios/Fixtures/web-logic.json pins it.
  public static func weightText(_ kg: Double) -> String {
    jsString(jsRound(kg * 100) / 100).replacingOccurrences(of: ".", with: ",")
  }

  /// A saved weight in a set's row, rounded as a field is ("22,56" for
  /// 22.555; `Format.fieldComma`); the row keeps the weight in full
  /// (`SetRow.setKg`), so an unchanged save keeps it (2026-12-08).
  public static func rowWeightText(_ kg: Double) -> String {
    Format.fieldComma(kg)
  }

  static func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  /// Every row's grey numbers (2026-11-26, answer 3a), nil for a warm-up. A
  /// working set last time had keeps last time's numbers. One it didn't
  /// (the first time, or past last time's count) shows the working set
  /// above in this workout, each number as typed there, else that set's own
  /// grey one. RIR stays last time's for the set (`lastTimeFor`), else 2.
  public static func hints(_ rows: [SetRow], last: [LastSet]) -> [SetHint?] {
    var out: [SetHint?] = []
    var working = 0
    // The working set above: its numbers as typed, else its own grey ones.
    var above: (kg: Double?, reps: Double?)? = nil
    for r in rows {
      if r.isWarmup {
        out.append(nil)
        continue
      }
      let rir = rirHint(lastTimeFor(last, working))
      let hint =
        working < last.count
        ? SetHint(weightKg: last[working].weightKg, reps: last[working].reps, rir: rir)
        : SetHint(weightKg: above?.kg, reps: above?.reps, rir: rir)
      out.append(hint)
      above = (r.kg ?? hint.weightKg, typedReps(r.reps) ?? hint.reps)
      working += 1
    }
    return out
  }

  /// Row `index`'s grey numbers (`hints`); nil for a warm-up or no such row.
  public static func hint(_ rows: [SetRow], _ index: Int, last: [LastSet]) -> SetHint? {
    rows.indices.contains(index) ? hints(rows, last: last)[index] : nil
  }

  static func typedReps(_ s: String) -> Double? { blank(s) ? nil : parseInt(s).map(Double.init) }

  /// Fills the row's empty reps/kg from its grey numbers; typed values stay.
  public static func fill(_ row: SetRow, _ hint: SetHint?) -> SetRow {
    guard let hint else { return row }
    var r = row
    if blank(r.reps), let reps = hint.reps { r.reps = jsString(reps) }
    if blank(r.weight), let kg = hint.weightKg { r.setKg(kg) }
    return r
  }

  /// A workout being trained, not one edited afterwards (2026-11-24): one
  /// that started on today's food day, decided when it opens. Opening an
  /// older one changes its numbers only: Done keeps its end time, a ✓
  /// gets no time and no rest runs, so its gym window stays where it was.
  public static func isLive(performedAt: Date?, now: Date) -> Bool {
    guard let performedAt else { return false }
    return FoodDay.foodDayKey(performedAt) == FoodDay.foodDayKey(now)
  }

  /// Whether a workout's stored end is a real one (2026-12-08 bug): set by
  /// Done, the Watch's Finish or by hand, so a later Done keeps it. That is
  /// an end with no ✓ time, or later than the last ✓. An end equal to the
  /// last ✓ is the one saves follow while training: Done still sets it.
  public static func isFinished(end: String?, ticks: [String]) -> Bool {
    guard let end = end.flatMap(parseMs) else { return false }
    guard let last = ticks.compactMap(parseMs).max() else { return true }
    return end > last
  }

  /// ✓: un-marks a done set; otherwise fills from last time (and its RIR, 2
  /// without one; none with RIR switched off) and marks it done. nil when the
  /// row stays empty. `at`: the ✓'s time; nil on a workout that isn't live
  /// (`isLive`).
  public static func toggleDone(_ row: SetRow, _ last: LastSet?, at: String?, withRir: Bool = true) -> SetRow? {
    toggleDone(row, hint: last.map(SetHint.init), at: at, withRir: withRir)
  }

  /// ✓ with the row's grey numbers (`hints`): the same, filling from them.
  public static func toggleDone(_ row: SetRow, hint: SetHint?, at: String?, withRir: Bool = true) -> SetRow? {
    if row.done {
      var r = row
      r.done = false
      r.doneAt = nil
      return r
    }
    var r = fill(row, hint)
    if blank(r.reps) && blank(r.weight) { return nil }
    if withRir && blank(r.rir) && !r.isWarmup { r.rir = String(hint?.rir ?? defaultRir) }
    r.done = true
    r.doneAt = at
    return r
  }

  /// The workout's exercises: its own list, else the template's; then any
  /// others it has sets for; unknown ids left out.
  public static func sessionExerciseIds(own: [String]?, template: [String], withSets: [String], known: Set<String>)
    -> [String]
  {
    var out: [String] = []
    var seen = Set<String>()
    for id in (own ?? template) + withSets where known.contains(id) && seen.insert(id).inserted { out.append(id) }
    return out
  }

  public static func doneCount(_ rows: [SetRow]?) -> Int { (rows ?? []).filter(\.done).count }

  public typealias Plan = (ids: [String], rowsByEx: [String: [SetRow]])

  /// `from` becomes `to` in its place, with fresh rows; the old rows go.
  public static func swapExercise(_ ids: [String], _ rowsByEx: [String: [SetRow]], from: String, to: String, rows: [SetRow])
    -> Plan
  {
    if from == to || !ids.contains(from) { return (ids, rowsByEx) }
    var next = rowsByEx
    next[from] = nil
    next[to] = rows
    return (ids.filter { $0 != to }.map { $0 == from ? to : $0 }, next)
  }

  /// Adds an exercise at the end (once).
  public static func addExercise(_ ids: [String], _ rowsByEx: [String: [SetRow]], id: String, rows: [SetRow]) -> Plan {
    if ids.contains(id) { return (ids, rowsByEx) }
    var next = rowsByEx
    next[id] = rows
    return (ids + [id], next)
  }

  /// Takes an exercise out of this workout, with its rows.
  public static func removeExercise(_ ids: [String], _ rowsByEx: [String: [SetRow]], id: String) -> Plan {
    var next = rowsByEx
    next[id] = nil
    return (ids.filter { $0 != id }, next)
  }

  /// Reorder (2026-11-12): the list after a drag, as `List.onMove` gives it
  /// (`to` counts places before the move, as SwiftUI's `move` does).
  public static func moved(_ ids: [String], from: IndexSet, to: Int) -> [String] {
    let picked = from.filter { ids.indices.contains($0) }
    let target = min(max(0, to), ids.count)
    let before = picked.filter { $0 < target }.count
    var rest = ids.enumerated().filter { !picked.contains($0.offset) }.map(\.element)
    rest.insert(contentsOf: picked.map { ids[$0] }, at: target - before)
    return rest
  }

  /// The template's order after a workout's reorder: its exercises that are
  /// in the workout take the workout's order, in the places they hold on the
  /// template; the others (not in this workout) stay where they are.
  /// Equal to `template` when the workout didn't change its order.
  public static func templateOrder(workout: [String], template: [String]) -> [String] {
    let inWorkout = Set(workout)
    var next = workout.filter { template.contains($0) }.makeIterator()
    return template.map { inWorkout.contains($0) ? (next.next() ?? $0) : $0 }
  }

  /// ✓ on row `i` finishes the exercise: every other set is done.
  public static func isLastSet(_ rows: [SetRow], _ i: Int) -> Bool {
    rows.indices.allSatisfy { $0 == i || rows[$0].done }
  }

  /// `parseInt(s, 10)`: leading whitespace, a sign, then digits; nil (NaN) without any.
  public static func parseInt(_ s: String) -> Int? {
    var t = Substring(s.trimmingCharacters(in: .whitespacesAndNewlines))
    var sign = 1
    if t.first == "-" || t.first == "+" {
      if t.first == "-" { sign = -1 }
      t = t.dropFirst()
    }
    let digits = t.prefix { $0.isASCII && $0.isNumber }
    guard !digits.isEmpty, let n = Int(digits.prefix(15)) else { return nil }
    return sign * n
  }

  /// The rows as the server stores them: empty rows dropped, positions
  /// across the session.
  public static func toSetInputs(_ exerciseIds: [String], _ rowsByEx: [String: [SetRow]]) -> [SetInput] {
    var out: [SetInput] = []
    var pos = 0
    for ex in exerciseIds {
      for r in rowsByEx[ex] ?? [] {
        let reps = parseInt(r.reps)
        let weight = r.kg
        let hasReps = (reps ?? 0) > 0
        let hasWeight = (weight ?? 0) > 0
        if !hasReps && !hasWeight { continue }
        let rir = r.rir.isEmpty ? nil : parseInt(r.rir)
        out.append(
          SetInput(
            id: r.id, exercise_id: ex, position: pos, reps: hasReps ? reps! : 0,
            weight_kg: hasWeight ? weight! : 0, is_warmup: r.isWarmup, rir: rir,
            done_at: r.done ? r.doneAt : nil))
        pos += 1
      }
    }
    return out
  }
}

/// The rest bar and the per-exercise rest and note.
public enum RestTimer {
  public static let defaultSeconds = 60
  public static let step = 15
  public static let minSeconds = 15
  public static let maxSeconds = 600
  public static let noteMax = 200

  /// Whole seconds left until `endAt` (ms), never below 0, from the clock.
  public static func left(_ endAt: Double, _ now: Double) -> Int { Int(max(0, ((endAt - now) / 1000).rounded(.up))) }

  /// Whole seconds past `endAt`: "+0:15" once rest is over.
  public static func over(_ endAt: Double, _ now: Double) -> Int { Int(max(0, ((now - endAt) / 1000).rounded(.down))) }

  public static func stepRest(_ seconds: Int, _ delta: Int) -> Int { min(maxSeconds, max(minSeconds, seconds + delta)) }

  /// Trimmed, at most 200 characters, nil when empty.
  public static func cleanNote(_ note: String) -> String? {
    let t = String(decoding: Array(note.trimmingCharacters(in: .whitespacesAndNewlines).utf16.prefix(noteMax)), as: UTF16.self)
    return t.isEmpty ? nil : t
  }

  /// 90 → "1:30".
  public static func mmss(_ s: Int) -> String {
    let m = Int((Double(s) / 60).rounded(.down))
    let sec = s - m * 60
    return "\(m):\(sec < 10 ? "0" : "")\(sec)"
  }
}
