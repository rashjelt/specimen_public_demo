// Step 8b2: the days the photo-day notification is set for. A wrong day
// would only show as a notification that never comes (or comes after the
// photo was taken), so it's checked here. 9.11.2026 is a Monday.
import Testing

@testable import HealthCore

private let mondays = Photos.Schedule(weekday: 1, frequency: .weekly, second: 4, cycleStart: nil)

@Suite struct PhotoReminderTests {
  @Test func dueTodayThenEachPhotoDay() {
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-02", today: "2026-11-09", mondays, postponed: nil, count: 3)
        == ["2026-11-09", "2026-11-16", "2026-11-23"])
    // No photos at all yet: the same.
    #expect(Photos.reminderDays(lastPhotoDay: nil, today: "2026-11-09", mondays, postponed: nil, count: 1) == ["2026-11-09"])
  }

  @Test func noneOnADayWhosePhotoIsTaken() {
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-09", today: "2026-11-09", mondays, postponed: nil, count: 2)
        == ["2026-11-16", "2026-11-23"])
  }

  @Test func noneOnTheDaysAPhotoIsLate() {
    // Tuesday after a missed Monday: Today shows it late; no notification.
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-02", today: "2026-11-10", mondays, postponed: nil, count: 1) == ["2026-11-16"])
  }

  @Test func tomorrowAndSkipMoveIt() {
    let tomorrow = Photos.Postpone(from: "2026-11-09", to: "2026-11-10")
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-02", today: "2026-11-09", mondays, postponed: tomorrow, count: 2)
        == ["2026-11-10", "2026-11-16"])
    let skip = Photos.Postpone(from: "2026-11-09", to: "2026-11-16")
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-02", today: "2026-11-09", mondays, postponed: skip, count: 2)
        == ["2026-11-16", "2026-11-23"])
  }

  @Test func twiceAWeekAndEveryTwoWeeks() {
    let twice = Photos.Schedule(weekday: 1, frequency: .twice, second: 4, cycleStart: nil)
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-09", today: "2026-11-09", twice, postponed: nil, count: 3)
        == ["2026-11-12", "2026-11-16", "2026-11-19"])
    let biweekly = Photos.Schedule(weekday: 1, frequency: .biweekly, second: 4, cycleStart: "2026-11-09")
    #expect(
      Photos.reminderDays(lastPhotoDay: "2026-11-02", today: "2026-11-09", biweekly, postponed: nil, count: 3)
        == ["2026-11-09", "2026-11-23", "2026-12-07"])
  }
}
