// Step 3's fixed answers (ios/Fixtures/web-logic.json → train, readiness):
// strength, comparisons, muscles, load, deload, the set rows,
// the rest timer, and HRV readiness with its night marks.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let train: TrainCases
  let readiness: ReadinessCases

  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private struct JSet: Decodable {
  let reps: Double
  let weightKg: Double
  let isWarmup: Bool
  let rir: Double?
  var metric: MetricSet { MetricSet(reps: reps, weightKg: weightKg, isWarmup: isWarmup, rir: rir) }
}

private struct JRow: Decodable {
  let reps: String
  let weight: String
  let isWarmup: Bool
  let rir: String
  let done: Bool
  let doneAt: String?
  var row: SetRow { SetRow(reps: reps, weight: weight, isWarmup: isWarmup, rir: rir, done: done, doneAt: doneAt) }
  func same(_ r: SetRow) -> Bool { row.sameValues(r) }

  /// The web filled an empty weight with last time's to 2 decimals
  /// (`weightText`, 22.555 → "22,56"); the phone shows the same text
  /// (`rowWeightText`) and keeps last time's weight in full behind it, so
  /// the next save keeps it (2026-12-08). The fixture file is unchanged.
  func sameFilled(_ r: SetRow, typed: JRow, last: LastSet?) -> Bool {
    if SessionSets.blank(typed.weight), let kg = last?.weightKg, weight == SessionSets.weightText(kg), r.kg != kg { return false }
    return row.sameValues(r)
  }
}

private struct JMuscles: Decodable {
  let primary: String
  let secondary: [String]
  var value: ExerciseMuscles { ExerciseMuscles(primary: primary, secondary: secondary) }
}

private struct JMark: Decodable {
  let alcoholG: Double
  let drinks: Double
  let nicotine: Double
  var value: NightMark { NightMark(alcoholG: alcoholG, drinks: drinks, nicotine: nicotine) }
}

private struct JNight: Decodable {
  let day: String
  let source: String
  let bedtimeStart: String?
  let bedtimeEnd: String?
  let onset: String?
  let asleepS: Double?
  let hrv: Double?
  let sleepScore: Double?
  let readiness: Double?
  let lowestHr: Double?
  let avgHr: Double?
  let latencyMin: Double?
  let efficiency: Double?
  let deepS: Double?
  let remS: Double?
  let mark: JMark?
  var value: Night {
    Night(
      day: day, source: Device(rawValue: source)!, bedtimeStart: bedtimeStart, bedtimeEnd: bedtimeEnd, onset: onset,
      asleepS: asleepS, hrv: hrv, sleepScore: sleepScore, readiness: readiness, lowestHr: lowestHr, avgHr: avgHr,
      latencyMin: latencyMin, efficiency: efficiency, deepS: deepS, remS: remS, mark: mark?.value)
  }
}

private struct TrainCases: Decodable {
  struct StrengthCase: Decodable { let sets: [JSet]; let volume: Double; let e1rm: Double?; let top: Double? }
  struct Compare: Decodable {
    struct S: Decodable { let date: String; let value: Double? }
    struct Out: Decodable { let current, last7, prev8to21, changePct: Double?; let direction: String? }
    let sessions: [S]; let ref: String; let out: Out
  }
  struct Guess: Decodable { let name: String; let out: JMuscles }
  struct Stored: Decodable {
    struct Ex: Decodable { let name: String; let muscle_group: String; let secondary_muscles: [String]? }
    let ex: Ex; let out: JMuscles; let text: String
  }
  struct Load: Decodable {
    struct T: Decodable { let muscles: JMuscles; let isWarmup: Bool; let date: String }
    struct Out: Decodable { let group: String; let thisWeek, direct, avg4w: Double; let status: String; let toAdd: Double }
    let sets: [T]; let ref: String; let out: [Out]
  }
  struct DeloadCase: Decodable {
    struct S: Decodable { let date: String; let exerciseId: String; let reps, weightKg: Double; let isWarmup: Bool; let rir: Double? }
    struct H: Decodable { let trend: String }
    struct W: Decodable { let start: String; let sets: Double }
    struct ST: Decodable { let pctPerWeek: Double?; let lifts: Int; let trend: String? }
    struct Out: Decodable {
      struct V: Decodable { let weeks: [W]; let baseline: Double?; let high: Bool?; let weeksSinceLighter: Int? }
      struct HB: Decodable { let below: Bool? }
      let level: String; let volume: V; let strength: ST; let hrv: HB
    }
    let name: String; let sets: [S]; let hrv: H?; let today: String; let weekly: [W]; let strength: ST; let out: Out
  }
  struct Slope: Decodable { struct P: Decodable { let x, y: Double }; let points: [P]; let out: Double? }
  struct SessionSetsCases: Decodable {
    struct WT: Decodable { let kg: Double; let out: String }
    struct LS: Decodable {
      let reps, weightKg: Double; let rir: Int?
      var last: LastSet { LastSet(reps: reps, weightKg: weightKg, rir: rir) }
    }
    struct LT: Decodable { let prev: [LS]; let i: Int; let out: LS? }
    struct Toggle: Decodable {
      let row: JRow; let last: LS?; let at: String; let withRir: Bool; let hint: Int; let fill: JRow; let out: JRow?
    }
    struct SEI: Decodable { let own: [String]?; let template, withSets, known, out: [String] }
    struct Plan: Decodable { let ids: [String]; let rowsByEx: [String: [JRow]] }
    struct Swap: Decodable { let ids: [String]; let rowsByEx: [String: [JRow]]; let from, to: String; let rows: [JRow]; let out: Plan }
    struct Add: Decodable { let ids: [String]; let rowsByEx: [String: [JRow]]; let id: String; let rows: [JRow]; let out: Plan }
    struct Remove: Decodable { let ids: [String]; let rowsByEx: [String: [JRow]]; let id: String; let out: Plan }
    struct Last: Decodable { let rows: [JRow]; let i: Int; let out: Bool }
    struct DC: Decodable { let rows: [JRow]?; let out: Int }
    struct TSI: Decodable {
      struct I: Decodable {
        let exercise_id: String; let position: Int; let reps: Int; let weight_kg: Double; let is_warmup: Bool
        let rir: Int?; let done_at: String?
      }
      let ids: [String]; let rowsByEx: [String: [JRow]]; let out: [I]
    }
    let weightText: [WT]; let lastTimeFor: [LT]; let toggle: [Toggle]; let sessionExerciseIds: [SEI]
    let swap: [Swap]; let add: [Add]; let remove: [Remove]; let isLastSet: [Last]; let doneCount: [DC]
    let toSetInputs: [TSI]
  }
  struct Rest: Decodable {
    struct T: Decodable { let endAt, now: Double; let out: Int }
    struct S: Decodable { let s, d, out: Int }
    struct N: Decodable { let n: String; let out: String? }
    struct M: Decodable { let s: Int; let out: String }
    // The fixed fixture's `extend` cases go unread: +30 s was removed (2026-11-29).
    let left, over: [T]; let step: [S]; let note: [N]; let mmss: [M]
  }
  let strength: [StrengthCase]
  let compare: [Compare]
  let guesses: [Guess]
  let stored: [Stored]
  let load: Load
  let deload: [DeloadCase]
  let slopes: [Slope]
  let sessionSets: SessionSetsCases
  let rest: Rest
}

private struct ReadinessCases: Decodable {
  struct JStatus: Decodable {
    let baselineMs, rolling7Ms, baselineSdLn: Double; let trend: String; let lastZ: Double?; let acuteLow: Bool
    let lastMark: JMark?; let markedLeftOut: Int
  }
  struct SetCase: Decodable { let name: String; let nights: [JNight]; let today: String; let status: JStatus? }
  struct Note: Decodable { struct O: Decodable { let trendLow: Bool; let markedLow: JMark? }; let name: String; let out: O }
  struct FromOne: Decodable {
    struct O: Decodable { let status: JStatus; let source: String }
    let oura: [JNight]; let today: String; let out: O?
  }
  struct Merge: Decodable { let oura, out: [JNight] }
  struct MarksCase: Decodable {
    struct Exp: Decodable { let at: String; let alcoholG, drinks, nicotine: Double }
    struct Row: Decodable {
      let id, day, startedAt: String; let endedAt, resumedAt, endAt, endSource, confirmedAt: String?; let noSleep: Bool
      var value: NightRow {
        NightRow(
          id: id, day: day, startedAt: startedAt, endedAt: endedAt, resumedAt: resumedAt, endAt: endAt,
          endSource: endSource, confirmedAt: confirmedAt, noSleep: noSleep)
      }
    }
    struct End: Decodable { let at, source: String }
    struct Resolved: Decodable { let end: End?; let logs: [String]; let sleepOnset: String? }
    struct MA: Decodable { let onset: Double; let out: JMark? }
    struct MT: Decodable { let m: JMark; let out: String }
    struct WM: Decodable { struct M: Decodable { let mark: JMark? }; let list: [M]; let out: Int }
    let nights: [JNight]; let exposures: [Exp]; let rows: [Row]; let logs: [String]; let now: Double
    let resolved: [Resolved]; let out: [JNight]; let markAt: [MA]; let texts: [MT]; let withoutMarked: [WM]
  }
  struct AlcoholCase: Decodable {
    struct I: Decodable { let grams: Double; let unit: String; let abv, serving: Double? }
    let item: I; let g, drinks: Double
  }
  struct Oura: Decodable {
    struct R: Decodable {
      let day: String; let bedtime_start, bedtime_end: String?
      let latency_s, total_sleep_s, hrv_avg, sleep_score, readiness_score, lowest_hr, avg_hr, efficiency, deep_s, rem_s: Double?
    }
    let row: R; let out: JNight
  }
  struct LogTimes: Decodable {
    struct Food: Decodable { struct It: Decodable { let substance: String? }; let eatenAt: String?; let items: [It] }
    struct Intake: Decodable { let substance, takenAt: String }
    let food: [Food]; let intake: [Intake]; let out: [String]
  }
  let sets: [SetCase]
  let notes: [Note]
  let fromOne: [FromOne]
  let merge: Merge
  let marks: MarksCase
  let alcohol: [AlcoholCase]
  let oura: Oura
  let logTimes: LogTimes
}

private let T = File.shared.train
private let R = File.shared.readiness

private func close(_ a: Double?, _ b: Double?, _ tol: Double = 1e-9) -> Bool {
  switch (a, b) {
  case (nil, nil): true
  case (let a?, let b?): abs(a - b) <= tol * max(1, abs(b))
  default: false
  }
}

private func rows(_ r: [String: [JRow]]) -> [String: [SetRow]] { r.mapValues { $0.map(\.row) } }

private func samePlan(_ p: SessionSets.Plan, _ w: TrainCases.SessionSetsCases.Plan) -> Bool {
  p.ids == w.ids && Set(p.rowsByEx.keys) == Set(w.rowsByEx.keys)
    && p.rowsByEx.allSatisfy { k, v in
      let o = w.rowsByEx[k]!
      return v.count == o.count && zip(v, o).allSatisfy { $1.same($0) }
    }
}

private func sameStatus(_ s: HrvStatus?, _ w: ReadinessCases.JStatus?) -> Bool {
  guard let s, let w else { return s == nil && w == nil }
  return close(s.baselineMs, w.baselineMs) && close(s.rolling7Ms, w.rolling7Ms) && close(s.baselineSdLn, w.baselineSdLn)
    && s.trend.rawValue == w.trend && close(s.lastZ, w.lastZ) && s.acuteLow == w.acuteLow && s.lastMark == w.lastMark?.value
    && s.markedLeftOut == w.markedLeftOut
}

private func sameNight(_ a: Night, _ w: JNight) -> Bool {
  let b = w.value
  return a.day == b.day && a.source == b.source && a.bedtimeStart == b.bedtimeStart && a.bedtimeEnd == b.bedtimeEnd
    && a.onset == b.onset && a.asleepS == b.asleepS && a.hrv == b.hrv && a.lowestHr == b.lowestHr
    && close(a.latencyMin, b.latencyMin) && close(a.efficiency, b.efficiency) && a.deepS == b.deepS && a.remS == b.remS
    && a.mark == b.mark && a.sleepScore == b.sleepScore && a.readiness == b.readiness
}

@Suite struct StrengthFixtureTests {
  @Test func sessions() {
    for c in T.strength {
      let sets = c.sets.map(\.metric)
      #expect(Strength.volumeLoad(sets) == c.volume)
      #expect(close(Strength.sessionE1rm(sets, rule: .web), c.e1rm))
      #expect(Strength.topSetWeight(sets) == c.top)
    }
  }

  @Test func comparisons() {
    for c in T.compare {
      let s = c.sessions.map { SessionValue(date: Timestamp.parse($0.date)!, value: $0.value) }
      let o = Strength.compareBlocks(s, refDate: Timestamp.parse(c.ref)!)
      #expect(o.current == c.out.current)
      #expect(close(o.last7, c.out.last7))
      #expect(close(o.prev8to21, c.out.prev8to21))
      #expect(close(o.changePct, c.out.changePct))
      #expect(o.direction?.rawValue == c.out.direction)
    }
  }

  @Test func slopes() {
    for c in T.slopes { #expect(close(Deload.slope(c.points.map { ($0.x, $0.y) }), c.out)) }
  }
}

@Suite struct MuscleFixtureTests {
  @Test func guesses() {
    for c in T.guesses { #expect(Muscles.guess(c.name) == c.out.value, "\(c.name)") }
  }

  @Test func stored() {
    for c in T.stored {
      let m = Muscles.of(name: c.ex.name, muscleGroup: c.ex.muscle_group, secondary: c.ex.secondary_muscles)
      #expect(m == c.out.value, "\(c.ex.name)")
      #expect(Muscles.text(m) == c.text)
    }
  }

  @Test func load() {
    let sets = T.load.sets.map { TaggedSet(muscles: $0.muscles.value, isWarmup: $0.isWarmup, date: Timestamp.parse($0.date)!) }
    // The fixture's own 12 groups: the web app had no Abs (2026-11-26).
    let out = Muscles.load(sets, groups: T.load.out.map(\.group), refDate: Timestamp.parse(T.load.ref)!)
    #expect(out.count == T.load.out.count)
    for (a, w) in zip(out, T.load.out) {
      #expect(a.group == w.group)
      #expect(a.thisWeek == w.thisWeek, "\(a.group)")
      #expect(a.direct == w.direct)
      #expect(close(a.avg4w, w.avg4w))
      #expect(a.status.rawValue == w.status)
      #expect(a.toAdd == w.toAdd)
    }
  }
}

@Suite struct DeloadFixtureTests {
  @Test func hints() {
    for c in T.deload {
      let sets = c.sets.map {
        DeloadSet(date: $0.date, exerciseId: $0.exerciseId, reps: $0.reps, weightKg: $0.weightKg, isWarmup: $0.isWarmup, rir: $0.rir)
      }
      let weekly = Deload.weeklySets(sets, today: c.today)
      #expect(weekly.map(\.start) == c.weekly.map(\.start), "\(c.name)")
      #expect(weekly.map(\.sets) == c.weekly.map(\.sets), "\(c.name)")
      let st = Deload.strengthTrend(sets, today: c.today)
      #expect(close(st.pctPerWeek, c.strength.pctPerWeek, 1e-7), "\(c.name): \(String(describing: st.pctPerWeek))")
      #expect(st.lifts == c.strength.lifts)
      #expect(st.trend?.rawValue == c.strength.trend)
      let hrv = c.hrv.map {
        HrvStatus(
          baselineMs: 60, rolling7Ms: 55, baselineSdLn: 0.1, trend: HrvStatus.Trend(rawValue: $0.trend)!, lastZ: nil,
          acuteLow: false, lastMark: nil, markedLeftOut: 0)
      }
      let o = Deload.hint(sets: sets, today: c.today, hrv: hrv)
      #expect(o.level.rawValue == c.out.level, "\(c.name)")
      #expect(close(o.volume.baseline, c.out.volume.baseline))
      #expect(o.volume.high == c.out.volume.high)
      #expect(o.volume.weeksSinceLighter == c.out.volume.weeksSinceLighter, "\(c.name)")
      #expect(o.hrvBelow == c.out.hrv.below)
    }
  }
}

@Suite struct SessionSetsFixtureTests {
  fileprivate let S = T.sessionSets

  @Test func weightTexts() {
    for c in S.weightText { #expect(SessionSets.weightText(c.kg) == c.out, "\(c.kg)") }
  }

  @Test func lastTime() {
    for c in S.lastTimeFor {
      let o = SessionSets.lastTimeFor(c.prev.map(\.last), c.i)
      #expect(o == c.out?.last)
    }
  }

  @Test func ticks() {
    for c in S.toggle {
      let last = c.last?.last
      #expect(SessionSets.rirHint(last) == c.hint)
      #expect(c.fill.sameFilled(SessionSets.fill(c.row.row, last.map(SetHint.init)), typed: c.row, last: last))
      let o = SessionSets.toggleDone(c.row.row, last, at: c.at, withRir: c.withRir)
      if let w = c.out {
        #expect(o.map { w.sameFilled($0, typed: c.row, last: last) } == true, "\(c.row) \(String(describing: c.last))")
      } else {
        #expect(o == nil)
      }
    }
  }

  @Test func exerciseLists() {
    for c in S.sessionExerciseIds {
      #expect(
        SessionSets.sessionExerciseIds(own: c.own, template: c.template, withSets: c.withSets, known: Set(c.known)) == c.out)
    }
    for c in S.swap {
      #expect(samePlan(SessionSets.swapExercise(c.ids, rows(c.rowsByEx), from: c.from, to: c.to, rows: c.rows.map(\.row)), c.out))
    }
    for c in S.add { #expect(samePlan(SessionSets.addExercise(c.ids, rows(c.rowsByEx), id: c.id, rows: c.rows.map(\.row)), c.out)) }
    for c in S.remove { #expect(samePlan(SessionSets.removeExercise(c.ids, rows(c.rowsByEx), id: c.id), c.out)) }
    for c in S.isLastSet { #expect(SessionSets.isLastSet(c.rows.map(\.row), c.i) == c.out) }
    for c in S.doneCount { #expect(SessionSets.doneCount(c.rows?.map(\.row)) == c.out) }
  }

  @Test func setInputs() {
    for c in S.toSetInputs {
      let o = SessionSets.toSetInputs(c.ids, rows(c.rowsByEx))
      #expect(o.count == c.out.count)
      for (a, w) in zip(o, c.out) {
        #expect(a.exercise_id == w.exercise_id && a.position == w.position && a.reps == w.reps)
        #expect(a.weight_kg == w.weight_kg && a.is_warmup == w.is_warmup && a.rir == w.rir && a.done_at == w.done_at)
      }
    }
  }

  @Test func restTimer() {
    let r = T.rest
    for c in r.left { #expect(RestTimer.left(c.endAt, c.now) == c.out) }
    for c in r.over { #expect(RestTimer.over(c.endAt, c.now) == c.out) }
    for c in r.step { #expect(RestTimer.stepRest(c.s, c.d) == c.out) }
    for c in r.note { #expect(RestTimer.cleanNote(c.n) == c.out) }
    for c in r.mmss { #expect(RestTimer.mmss(c.s) == c.out) }
  }
}

@Suite struct ReadinessFixtureTests {
  @Test func hrvStatus() {
    for c in R.sets {
      #expect(sameStatus(Readiness.hrvStatus(c.nights.map(\.value), today: c.today), c.status), "\(c.name)")
    }
    for (c, n) in zip(R.sets, R.notes) {
      let o = Readiness.note(Readiness.hrvStatus(c.nights.map(\.value), today: c.today))
      #expect(o.trendLow == n.out.trendLow, "\(n.name)")
      #expect(o.markedLow == n.out.markedLow?.value, "\(n.name)")
    }
  }

  // Specimen reads only Oura's nights (2026-11-21): the fixtures' Oura answers
  // must hold, and where the fixtures fell back on the Watch, Oura had none.
  @Test func ouraOnly() {
    for c in R.fromOne {
      let s = Readiness.hrvStatus(c.oura.map(\.value), today: c.today)
      if c.out?.source == Device.oura.rawValue { #expect(sameStatus(s, c.out?.status)) } else { #expect(s == nil) }
    }
    let nights = Readiness.sleptNights(R.merge.oura.map(\.value))
    let web = R.merge.out.filter { $0.value.source == .oura }
    #expect(nights.count == web.count && !web.isEmpty)
    for (a, w) in zip(nights, web) { #expect(sameNight(a, w), "\(a.day)") }
  }

  @Test func marks() {
    let m = R.marks
    let exposures = m.exposures.map { Exposure(at: $0.at, alcoholG: $0.alcoholG, drinks: $0.drinks, nicotine: $0.nicotine) }
    let resolved = m.rows.map { NightsOut.resolve($0.value, logs: m.logs, onsets: m.nights.map(\.onset), now: m.now) }
    for (a, w) in zip(resolved, m.resolved) {
      #expect(a.end?.at == w.end?.at && a.end?.source == w.end?.source, "\(a.row.startedAt)")
      #expect(a.logs == w.logs)
      #expect(a.sleepOnset == w.sleepOnset)
    }
    let marked = Marks.mark(m.nights.map(\.value), exposures: exposures, nightsOut: resolved)
    for (a, w) in zip(marked, m.out) { #expect(a.mark == w.mark?.value, "\(a.day)") }
    for c in m.markAt { #expect(Marks.at(c.onset, exposures) == c.out?.value) }
    for c in m.texts { #expect(Marks.text(c.m.value) == c.out) }
    for c in m.withoutMarked { #expect(Marks.withoutMarked(c.list) { $0.mark?.value }.count == c.out) }
  }

  @Test func alcoholAndLogs() {
    for c in R.alcohol {
      let i = AlcoholItem(grams: c.item.grams, unit: c.item.unit, abv: c.item.abv, serving: c.item.serving)
      #expect(Alcohol.itemsAlcoholG([i]) == c.g)
      #expect(Alcohol.itemsDrinks([i]) == c.drinks)
    }
    let r = R.oura.row
    let n = Night.oura(
      day: r.day, bedtimeStart: r.bedtime_start, bedtimeEnd: r.bedtime_end, latencyS: r.latency_s,
      totalSleepS: r.total_sleep_s, hrv: r.hrv_avg, sleepScore: r.sleep_score, readiness: r.readiness_score,
      lowestHr: r.lowest_hr, avgHr: r.avg_hr, efficiency: r.efficiency, deepS: r.deep_s, remS: r.rem_s)
    #expect(sameNight(n, R.oura.out))
    let l = R.logTimes
    #expect(
      NightsOut.logTimes(
        food: l.food.map { ($0.eatenAt, $0.items.map(\.substance)) }, intake: l.intake.map { ($0.substance, $0.takenAt) })
        == l.out)
  }
}
