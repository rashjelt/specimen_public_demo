// The gym window from the log (Apple Health step 2, plan 14a, 2026-11-18).
import Foundation
import HealthCore
import Testing

@Suite struct GymWindowTests {
  static func at(_ hm: String) -> String { "2026-11-14T\(hm):00Z" }

  @Test func startTapToLastTickWithDoneWideningTheMatch() {
    let s = GymWindow.session(
      startTap: Self.at("11:00"), ticks: [Self.at("11:34"), Self.at("11:02"), Self.at("11:15")], done: Self.at("11:42"),
      storedStart: Self.at("11:02"), sets: GymSets(upper: 3))
    #expect(s == GymSession(start: Self.at("11:00"), end: Self.at("11:34"), sets: GymSets(upper: 3), matchEnd: Self.at("11:42")))
    #expect(s?.matchStart == Self.at("11:00"))
  }

  @Test func startMoreThan15MinutesBeforeTheFirstTickUsesTheFirstTick() {
    let early = GymWindow.session(
      startTap: Self.at("10:44"), ticks: [Self.at("11:00"), Self.at("11:30")], done: nil, storedStart: nil)
    #expect(early?.start == Self.at("11:00"))
    let exactly15 = GymWindow.session(
      startTap: Self.at("10:45"), ticks: [Self.at("11:00"), Self.at("11:30")], done: nil, storedStart: nil)
    #expect(exactly15?.start == Self.at("10:45"))
    #expect(exactly15?.matchEnd == Self.at("11:30"))
  }

  @Test func doneBeforeTheLastTickMatchesToTheLastTick() {
    let s = GymWindow.session(
      startTap: Self.at("11:00"), ticks: [Self.at("11:05"), Self.at("11:50")], done: Self.at("11:45"), storedStart: nil)
    #expect(s?.end == Self.at("11:50"))
    #expect(s?.matchEnd == Self.at("11:50"))
  }

  @Test func ticksAreOrderedByTimeNotText() {
    // 13:10+02:00 is 11:10Z, before 11:20Z although it sorts after as text.
    let s = GymWindow.session(
      startTap: nil, ticks: ["2026-11-14T11:20:00Z", "2026-11-14T13:10:00+02:00"], done: nil, storedStart: nil)
    #expect(s?.start == "2026-11-14T13:10:00+02:00")
    #expect(s?.end == "2026-11-14T11:20:00Z")
  }

  @Test func noTickKeepsTheStoredWindowOrNothing() {
    // Start tapped, nothing ticked, nothing stored.
    #expect(GymWindow.session(startTap: Self.at("11:00"), ticks: [], done: nil, storedStart: nil) == nil)
    #expect(GymWindow.session(startTap: Self.at("11:00"), ticks: [], done: Self.at("11:40"), storedStart: nil) == nil)
    let old = GymWindow.session(
      startTap: Self.at("10:00"), ticks: [], done: Self.at("11:40"), storedStart: Self.at("11:00"), sets: GymSets(leg: 2))
    #expect(old == GymSession(start: Self.at("11:00"), end: Self.at("11:40"), sets: GymSets(leg: 2)))
  }

  @Test func oneTickHasNoMinutes() {
    #expect(
      GymWindow.session(startTap: Self.at("11:20"), ticks: [Self.at("11:20")], done: nil, storedStart: nil) == nil)
  }

  /// A made-up day shaped like a real one: the Watch ran 16:10–17:12
  /// (9 MET), the last ✓ at 16:38, Done at 16:47. Ending at the last ✓ puts
  /// 45 % of it inside, so all 62 min would count at 9 MET; the wider window
  /// matches it, and its minutes outside the gym's own window are the usual
  /// awake minute.
  @Test func widerWindowMatchesAWatchStretchThatRunsPastTheLastTick() {
    let day = GymDay(
      day: "2026-11-14", activeKcal: 1000, kcalPerMetMin: 1, halfHourKcal: nil,
      stretches: [FlatStretch(start: Self.at("16:10"), end: Self.at("17:12"), met: 9)], usual: 0.5)
    let body = GymBody(kg: 80)
    let narrow = GymSession(start: Self.at("16:10"), end: Self.at("16:38"))
    let wide = GymSession(start: Self.at("16:10"), end: Self.at("16:38"), matchEnd: Self.at("16:47"))
    // Gym: 28 min at 3.5 MET for 80 kg = 93.3 kcal.
    let n = ActivityMinutes.gymCorrection(day, sessions: [narrow], body: body)
    #expect(n?.watchKcal == nil)
    #expect(n?.activeKcal == 1093)
    // Removed 8 × 62 = 496; 34 min outside the own window at 0.5 = 17.
    let w = ActivityMinutes.gymCorrection(day, sessions: [wide], body: body)
    #expect(w?.watchKcal == 496)
    #expect(w?.gymKcal == 93)
    #expect(w?.activeKcal == 614)
  }

  /// An old workout reopened days later took the edit's time for a new ✓
  /// and for Done (before 2026-11-24): both are left out, so it keeps its
  /// own day's window.
  @Test func aTickOrDoneOnALaterFoodDayIsLeftOut() {
    let s = GymWindow.session(
      startTap: Self.at("11:00"), ticks: [Self.at("11:05"), Self.at("11:40"), "2026-11-15T09:00:00Z"],
      done: "2026-11-15T09:01:00Z", storedStart: nil)
    #expect(s == GymSession(start: Self.at("11:00"), end: Self.at("11:40"), matchEnd: Self.at("11:40")))
    // Without ✓ times: a Done days later leaves no window.
    #expect(
      GymWindow.session(startTap: Self.at("10:00"), ticks: [], done: "2026-11-15T09:01:00Z", storedStart: Self.at("11:00"))
        == nil)
  }

  /// Workout polish 6a (2026-11-26), worked by hand in docs/decisions.md
  /// "Watch calories": Start 17:00, ✓ 17:30 and 17:50, Done 17:52, the
  /// Watch's stretch 17:00–17:52 at 6 MET, 1 kcal per MET-minute, usual 0.5.
  @Test func aWatchWorkoutIsMatchedFromStartAPhoneOneFromTheFirstTick() {
    func session(watch: Bool) -> GymSession? {
      GymWindow.session(
        startTap: Self.at("17:00"), ticks: [Self.at("17:30"), Self.at("17:50")], done: Self.at("17:52"), storedStart: nil,
        watchRecorded: watch)
    }
    let phone = session(watch: false)
    let watch = session(watch: true)
    // The gym's own minutes are the same: the 30-min warm-up stays out.
    #expect(phone == GymSession(start: Self.at("17:30"), end: Self.at("17:50"), matchEnd: Self.at("17:52")))
    #expect(
      watch
        == GymSession(
          start: Self.at("17:30"), end: Self.at("17:50"), matchStart: Self.at("17:00"), matchEnd: Self.at("17:52")))

    let day = GymDay(
      day: "2026-11-14", activeKcal: 1000, kcalPerMetMin: 1, halfHourKcal: nil,
      stretches: [FlatStretch(start: Self.at("17:00"), end: Self.at("17:52"), met: 6)], usual: 0.5)
    let body = GymBody(kg: 80)
    // Gym: 20 min at 3.5 MET for 80 kg = 66.7 kcal.
    // Phone: 22 of 52 min inside 17:30–17:52, under half: the stretch is kept.
    let p = ActivityMinutes.gymCorrection(day, sessions: [phone!], body: body)
    #expect(p?.watchKcal == nil)
    #expect(p?.gymKcal == 67)
    #expect(p?.activeKcal == 1067)
    // Watch: all 52 min inside: 5 × 52 = 260 out; 32 min outside the own
    // window at 0.5 = 16 back; 1000 − 260 + 16 + 66.7 = 822.7.
    let w = ActivityMinutes.gymCorrection(day, sessions: [watch!], body: body)
    #expect(w?.watchKcal == 260)
    #expect(w?.gymKcal == 67)
    #expect(w?.activeKcal == 823)
  }

  @Test func aWatchStartWithin15MinutesOrAfterTheFirstTickMatchesAsBefore() {
    let near = GymWindow.session(
      startTap: Self.at("17:20"), ticks: [Self.at("17:30"), Self.at("17:50")], done: nil, storedStart: nil,
      watchRecorded: true)
    #expect(near?.start == Self.at("17:20") && near?.matchStart == Self.at("17:20"))
    let late = GymWindow.session(
      startTap: Self.at("17:40"), ticks: [Self.at("17:30"), Self.at("17:50")], done: nil, storedStart: nil,
      watchRecorded: true)
    #expect(late?.start == Self.at("17:30") && late?.matchStart == Self.at("17:30"))
  }

  /// The recording's end (decisions.md "Watch calories"): Done when it is
  /// after the recording's start and before now, else now.
  @Test func theRecordingEndsAtDoneWhenDoneIsBetweenStartAndNow() {
    let start = Timestamp.parse(Self.at("17:00"))!
    let now = Timestamp.parse(Self.at("17:58"))!
    let done = Timestamp.parse(Self.at("17:52"))!
    // The phone's Done reached the Watch 6 min late: the recording ends at 17:52.
    #expect(GymWindow.recordingEnd(done: done, start: start, now: now) == done)
    // No Done (Delete, a discarded recording): now.
    #expect(GymWindow.recordingEnd(done: nil, start: start, now: now) == now)
    // Done later than the Watch's clock (the phone's clock ahead): now.
    #expect(GymWindow.recordingEnd(done: Timestamp.parse(Self.at("17:59")), start: start, now: now) == now)
    // Done before the recording began (restarted after a relaunch): now.
    #expect(GymWindow.recordingEnd(done: Timestamp.parse(Self.at("16:59")), start: start, now: now) == now)
    #expect(GymWindow.recordingEnd(done: start, start: start, now: now) == now)
  }

  /// Live: a workout that started on today's food day (04:00 to 04:00).
  @Test func liveOnlyOnItsOwnFoodDay() {
    let start = FoodDay.start(of: "2026-11-14").addingTimeInterval(7 * 3600)  // 11:00
    #expect(SessionSets.isLive(performedAt: start, now: start.addingTimeInterval(2 * 3600)))
    // 03:00 the next morning is still the same food day.
    #expect(SessionSets.isLive(performedAt: start, now: FoodDay.start(of: "2026-11-15").addingTimeInterval(-3600)))
    #expect(!SessionSets.isLive(performedAt: start, now: FoodDay.start(of: "2026-11-15").addingTimeInterval(60)))
    #expect(!SessionSets.isLive(performedAt: nil, now: start))
  }
}
