// Marking a day on screen (docs/skip-day-plan.md step 3): what the sheet opens
// with, what its button does, and when a log on a marked day asks first.
// Expected values written by hand from the plan's rules.
import Foundation
import Testing

@testable import HealthCore

@Suite struct DayMarkPickTests {
  let rows = [
    DayMarkRow(day: "2026-11-20", food: true, substances: false),
    DayMarkRow(day: "2026-11-21", food: false, substances: true),
    DayMarkRow(day: "2026-11-22", food: true, substances: true),
  ]

  @Test func theSheetOpensOnAMarkedDayWithItsOwnSwitches() {
    #expect(
      DayMarks.opening(rows, day: "2026-11-21", fromSubstances: false)
        == DayMarkPick(from: "2026-11-21", to: "2026-11-21", food: false, substances: true))
    // An unmarked day: Food opens with both on, Substances with food off.
    #expect(
      DayMarks.opening(rows, day: "2026-11-23", fromSubstances: false)
        == DayMarkPick(from: "2026-11-23", to: "2026-11-23", food: true, substances: true))
    #expect(DayMarks.opening(rows, day: "2026-11-23", fromSubstances: true).food == false)
  }

  @Test func theButtonRemovesOneMarkedDayWithBothOff() {
    let off = DayMarkPick(from: "2026-11-22", to: "2026-11-22", food: false, substances: false)
    #expect(DayMarks.save(off, rows) == .remove(day: "2026-11-22"))
    // A range, or one unmarked day: a save, which refuses both off.
    var range = off
    range.to = "2026-11-24"
    #expect(DayMarks.save(range, rows) == .mark(range))
    let unmarked = DayMarkPick(from: "2026-11-23", to: "2026-11-23", food: false, substances: false)
    #expect(DayMarks.save(unmarked, rows) == .mark(unmarked))
    let changed = DayMarkPick(from: "2026-11-22", to: "2026-11-22", food: true, substances: false)
    #expect(DayMarks.save(changed, rows) == .mark(changed))
  }

  @Test func movingTheDaysKeepsARangeAndShowsAMarkedDaysSwitches() {
    let p = DayMarkPick(from: "2026-11-24", to: "2026-11-26", food: true, substances: true)
    #expect(DayMarks.moving(p, from: "2026-11-27", rows).to == "2026-11-27")
    #expect(DayMarks.moving(p, from: "2026-11-25", rows).to == "2026-11-26")
    // To before From stays at From.
    #expect(DayMarks.moving(p, to: "2026-11-20", rows).to == "2026-11-24")
    // A day ahead marked earlier (here the 21st, substances only), reached
    // with both pickers: its switches show, and both off removes it.
    let today = DayMarkPick(from: "2026-11-19", to: "2026-11-19", food: true, substances: true)
    let onIt = DayMarks.moving(today, from: "2026-11-21", rows)
    #expect(onIt == DayMarkPick(from: "2026-11-21", to: "2026-11-21", food: false, substances: true))
    var off = onIt
    off.substances = false
    #expect(DayMarks.save(off, rows) == .remove(day: "2026-11-21"))
  }

  @Test func theEarliestDayIsTheFirstLog() {
    #expect(DayMarks.firstDay(firstLog: "2026-08-30", today: "2026-11-28") == "2026-08-30")
    #expect(DayMarks.firstDay(firstLog: nil, today: "2026-11-28") == "2026-11-28")
    #expect(DayMarks.firstDay(firstLog: "2026-12-01", today: "2026-11-28") == "2026-11-28")
  }

  @Test func aLogAsksOnlyWhenItLandsOnAFlagItCountsToward() {
    let meal = LogKinds.foodEntry(substances: [nil, nil])
    let coffeeWithMilk = LogKinds.foodEntry(substances: [nil, "caffeine"])
    #expect(meal == LogKinds(food: true, substances: false) && coffeeWithMilk == LogKinds(food: true, substances: true))
    // A meal on a food-marked day asks; on a substances-only day it doesn't.
    #expect(DayMarks.asks(rows, day: "2026-11-20", kinds: meal, kept: [:]) == LogKinds(food: true, substances: false))
    #expect(DayMarks.asks(rows, day: "2026-11-21", kinds: meal, kept: [:]) == nil)
    // Nicotine on a food-only day doesn't; on the both day it asks for substances.
    #expect(DayMarks.asks(rows, day: "2026-11-20", kinds: .intake, kept: [:]) == nil)
    #expect(DayMarks.asks(rows, day: "2026-11-22", kinds: .intake, kept: [:]) == LogKinds(food: false, substances: true))
    #expect(DayMarks.asks(rows, day: "2026-11-22", kinds: coffeeWithMilk, kept: [:]) == LogKinds(food: true, substances: true))
    // Asked once per flag: after "Keep it not logged" for a meal, the 22nd
    // asks no more for food, but nicotine still asks for substances.
    let kept = DayMarks.keeping([:], day: "2026-11-22", LogKinds(food: true, substances: false))
    #expect(DayMarks.asks(rows, day: "2026-11-22", kinds: meal, kept: kept) == nil)
    #expect(DayMarks.asks(rows, day: "2026-11-22", kinds: .intake, kept: kept) == LogKinds(food: false, substances: true))
    #expect(DayMarks.asks(rows, day: "2026-11-22", kinds: coffeeWithMilk, kept: kept) == LogKinds(food: false, substances: true))
    #expect(DayMarks.asks(rows, day: "2026-11-23", kinds: coffeeWithMilk, kept: [:]) == nil)
  }

  @Test func countingAgainTakesOffOnlyTheFlagsItNames() {
    #expect(
      DayMarks.countingAgain(rows[2], LogKinds(food: true, substances: false))
        == DayMarkRow(day: "2026-11-22", food: false, substances: true))
    #expect(DayMarks.countingAgain(rows[2], LogKinds(food: true, substances: true)) == nil)
    #expect(DayMarks.countingAgain(rows[0], .intake) == rows[0])
    #expect(DayMarks.countingAgain(rows[0], LogKinds(food: true, substances: false)) == nil)
  }
}
