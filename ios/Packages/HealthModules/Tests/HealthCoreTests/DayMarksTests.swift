// A day marked not logged (docs/skip-day-plan.md step 1): the days a pick
// covers and its refusals, what a food mark does to counting and to a
// Fasted answer. The week's numbers are the hand-worked case in
// docs/decisions.md "A day marked not logged: step 1".
import Foundation
import Testing

@testable import HealthCore

/// One meal of `kcal` (100 g of a food with that many kcal per 100 g).
private func meal(_ day: String, _ kcal: Double, at: String? = nil) -> EntryLike {
  EntryLike(day: day, eatenAt: at, items: [.init(grams: 100, per100: Per100(kcal: kcal, protein: 0, carbs: 0, fat: 0, fiber: nil))])
}

@Suite struct DayMarksTests {
  /// Mon–Thu 2–5 Nov 2026: 2 100, 1 900, 2 000 kcal and an 800 kcal
  /// breakfast on the marked Thursday.
  private let week = [
    meal("2026-11-02", 2100), meal("2026-11-03", 1900), meal("2026-11-04", 2000), meal("2026-11-05", 800),
  ]

  @Test func aFoodMarkedDayIsNotCountedAndUndoCountsItAgain() {
    let marked = DayMarks.countedDays(week, fasted: [], foodMarked: ["2026-11-05"])
    let r = Nutrition.summarizeWeek(marked, "2026-11-05", goal: { _ in nil })
    #expect(r.range.daysLogged == 3 && r.range.avgKcal == 2000 && r.range.totalKcal == 6000)
    // The day keeps what was logged on it, for Food to show.
    #expect(marked["2026-11-05"]?.totals.kcal == 800 && marked["2026-11-05"]?.logged == false)
    #expect(marked["2026-11-05"]?.hasMeal == true)

    let undone = DayMarks.countedDays(week, fasted: [], foodMarked: [])
    let u = Nutrition.summarizeWeek(undone, "2026-11-05", goal: { _ in nil })
    #expect(u.range.daysLogged == 4 && u.range.avgKcal == 1700)
    #expect(undone == Nutrition.summarizeDays(week))
  }

  @Test func aFoodMarkOutweighsAFastedAnswer() {
    // A Fasted day with nothing logged is a logged day, unless marked.
    let days = DayMarks.countedDays([], fasted: ["2026-11-06"], foodMarked: ["2026-11-06"])
    #expect(Nutrition.loggedDay(days, "2026-11-06") == nil)
    // Today's question isn't asked for a food-marked day.
    #expect(Nutrition.fastingQuestion([:], [], "2026-11-06") == 0)
    #expect(Nutrition.fastingQuestion([:], [], "2026-11-06", foodMarked: ["2026-11-06"]) == nil)
  }

  @Test func theFilterDropsOnlyFoodMarkedDays() {
    let kept = DayMarks.counted(week, day: \.day, without: ["2026-11-03", "2026-11-05"])
    #expect(kept.map(\.day) == ["2026-11-02", "2026-11-04"])
    let rows = [
      DayMarkRow(day: "2026-11-03", food: true, substances: false), DayMarkRow(day: "2026-11-04", food: false, substances: true),
      DayMarkRow(day: "2026-11-05", food: true, substances: true),
    ]
    #expect(DayMarks.foodDays(rows) == ["2026-11-03", "2026-11-05"])
    #expect(DayMarks.substanceDays(rows) == ["2026-11-04", "2026-11-05"])
  }

  @Test func aPickCoversItsDaysAndIsRefusedWhenItCantBeSaved() throws {
    let today = "2026-11-28"
    #expect(try DayMarks.days(from: "2026-11-27", to: "2026-12-02", food: true, substances: false, today: today)
      == ["2026-11-27", "2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02"])
    #expect(try DayMarks.days(from: today, to: today, food: false, substances: true, today: today) == [today])
    // 30 days ahead is the last day allowed.
    #expect(try DayMarks.days(from: "2026-12-28", to: "2026-12-28", food: true, substances: true, today: today) == ["2026-12-28"])

    func refused(_ r: DayMarks.Refusal, _ from: String, _ to: String, food: Bool = true, substances: Bool = false) {
      #expect(throws: r) { try DayMarks.days(from: from, to: to, food: food, substances: substances, today: today) }
    }
    refused(.nothingMarked, today, today, food: false)
    refused(.notADay, "2026-11-5", today)
    refused(.notADay, "2026-02-30", "2026-03-01")
    refused(.notADay, today, "tomorrow")
    refused(.fromAfterTo, "2026-11-28", "2026-11-27")
    refused(.tooFarAhead, "2026-12-29", "2026-12-29")
    refused(.tooFarAhead, today, "2026-12-29")
  }
}
