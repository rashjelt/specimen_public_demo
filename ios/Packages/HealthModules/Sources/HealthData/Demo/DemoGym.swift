// The demo's workouts: a template's exercises, a warm-up and three sets for
// the main lifts, three for the others, the weights rising over the year
// (made up, as her split and top sets in the plan).
import Foundation
import HealthCore

extension Demo {
  static func logGym(_ template: String, at start: Double, day d: DemoDay, year: DemoYear, lib: DemoLibrary, in db: LocalDatabase)
    throws
  {
    guard let t = lib.templates[template] else { return }
    let p = year.p
    // Stronger until her cut, then holding; a little more in her last month at maintenance.
    let lastPhase = DemoYear.days - (p.phases.last?.days ?? 0)
    let late = d.index >= lastPhase ? p.lateGain * Double(d.index - lastPhase) / Double(max(1, DemoYear.days - lastPhase)) : 0
    let gain = p.strengthGain * min(1, Double(d.index) / Double(p.gainDays)) + late
    let session = try db.startSession(templateId: t.id, now: Date(timeIntervalSince1970: start / 1000))
    var rng = DemoRandom(seed: 0x6E1_0000 &+ UInt64(d.index))
    var sets: [SetInput] = []
    var at = start + 4 * 60_000
    func minutes(_ r: ClosedRange<Double>) -> Double { (r.lowerBound + rng.unit() * (r.upperBound - r.lowerBound)) * 60_000 }
    // Rests as a person takes them: longer after a main lift's sets, shorter
    // after an accessory's; the set itself takes its time too (sessions ran
    // 29–46 min for 20 sets until 2026-11-29).
    var restAfterLast = 0.0
    var times: [Double] = []
    func add(_ exercise: String, _ reps: Int, _ kg: Double, warmup: Bool, rir: Int?, rest: ClosedRange<Double>) {
      // Now and then a set ends a rep sooner or later than planned.
      let felt = rir.map { r in rng.chance(0.12) ? max(0, r + (rng.chance(0.5) ? -1 : 1)) : r }
      at += minutes(0.5...0.9)
      times.append(at)
      sets.append(
        SetInput(
          id: UUID().uuidString.lowercased(), exercise_id: exercise, position: sets.count, reps: reps, weight_kg: kg,
          is_warmup: warmup, rir: felt, done_at: nil))
      restAfterLast = minutes(rest)
      at += restAfterLast
    }
    // Rest days and the day's form move a set by a rep now and then.
    let form = (d.index * 7 + template.count) % 5 == 0 ? -1 : 0
    for (n, (exercise, lift)) in t.lifts.enumerated() {
      // Setting up the next exercise.
      if n > 0 { at += minutes(1...2.5) }
      let step = Equipment.step(lift.equipment)
      func kg(_ share: Double) -> Double { lift.kg == 0 ? 0 : max(step, jsRound(lift.kg * share / step) * step) }
      if lift.main {
        let top = kg(1 + gain)
        add(exercise, 8, kg((1 + gain) * 0.5), warmup: true, rir: nil, rest: 1.5...2.5)
        add(exercise, lift.reps + form, top, warmup: false, rir: 1, rest: 2.5...4)
        // Back-off sets at 90 %, the last one now and then a rep short.
        for k in 1..<lift.sets {
          let last = k == lift.sets - 1
          add(
            exercise, lift.reps + 1 + form - (last && rng.chance(0.3) ? 1 : 0), kg((1 + gain) * 0.9), warmup: false, rir: 2,
            rest: last ? 2...3 : 2.5...4)
        }
      } else {
        let working = Self.accessory(kg: lift.kg, reps: lift.reps, step: step, gain: gain * Self.accessoryGainShare)
        for k in 0..<lift.sets {
          add(exercise, working.reps - (k == lift.sets - 1 ? 1 : 0) + form, working.kg, warmup: false, rir: 2, rest: 1.2...2.2)
        }
      }
    }
    // Done after the last set, not after its rest; a long draw squeezed into
    // `DemoYear.gymMinutes`, which meals and a night out keep clear of.
    let drawn = at - restAfterLast + 60_000
    let squeeze = min(1, DemoYear.gymMinutes * 60_000 / (drawn - start))
    let end = start + (drawn - start) * squeeze
    sets = zip(sets, times).map { s, t in
      SetInput(
        id: s.id, exercise_id: s.exercise_id, position: s.position, reps: s.reps, weight_kg: s.weight_kg,
        is_warmup: s.is_warmup, rir: s.rir, done_at: isoString(ms: start + (t - start) * squeeze))
    }
    try db.saveSessionSets(
      sessionId: session, sets: sets, finishedAt: isoString(ms: end), now: Date(timeIntervalSince1970: end / 1000))
  }

  /// Accessories gain this many times the main lifts' share: small lifts
  /// start further from what she can do (made up, 2026-11-29).
  static let accessoryGainShare = 3.0

  /// An accessory's working weight and reps as she trains it: her
  /// strength (Epley's 1RM of the template's weight × reps, grown by `gain`)
  /// on the heaviest step she can lift for at least 2 reps under the
  /// template's reps, the reps climbing to 2 over it until the next step
  /// (a 5 kg cable step is a third of a 15 kg face pull; with the weight
  /// rounded, 12 of 20 exercises never moved all year, 2026-11-29). A
  /// bodyweight one adds reps.
  static func accessory(kg: Double, reps: Int, step: Double, gain: Double) -> (kg: Double, reps: Int) {
    let low = Double(reps - 2)
    guard kg > 0 else { return (0, reps + Int(gain * 12)) }
    let oneRm = Strength.epley(kg, Double(reps)) * (1 + gain)
    // The 1e-9: 21 / 15 is a hair under 1.4 in floating point, and 12 reps would floor to 11.
    let w = max(step, (oneRm / Strength.epley(1, low) / step + 1e-9).rounded(.down) * step)
    return (w, min(reps + 2, max(reps - 2, Int((Strength.epleyRepsDivisor * (oneRm / w - 1) + 1e-9).rounded(.down)))))
  }
}
