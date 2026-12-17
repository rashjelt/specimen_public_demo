// Specimen's Hard sets per muscle (2026-11-12): whole food days from 04:00
// (Helsinki: UTC+2 in November, UTC+3 until 25.10.), Week = today and the 6 before, Month = 30
// food days × 7/30. Specimen only, so no web fixture.
import Foundation
import Testing

@testable import HealthCore

private let bench = ExerciseMuscles(primary: "Chest", secondary: ["Triceps"])

private func set(_ iso: String, warmup: Bool = false) -> TaggedSet {
  TaggedSet(muscles: bench, isWarmup: warmup, date: Timestamp.parse(iso)!)
}

private func row(_ rows: [MuscleHardSets], _ group: String) -> MuscleHardSets {
  rows.first { $0.group == group }!
}

@Suite struct HardSetsTests {
  @Test func foodDaysNotRollingHours() {
    let sets = [
      set("2026-11-06T02:30:00Z"),  // 04:30 on 6.11.: the week's first food day
      set("2026-11-06T01:30:00Z"),  // 03:30 on 6.11. is still 5.11.: month only
      set("2026-11-13T01:00:00Z"),  // 03:00 on 13.11. is still today, 12.11.
      set("2026-11-13T03:00:00Z"),  // tomorrow's food day: not counted
      set("2026-10-14T01:30:00Z"),  // 04:30 (summer time, UTC+3): the month's first food day
      set("2026-10-14T00:30:00Z"),  // 03:30 on 14.10. is still 13.10.: outside the month
      set("2026-11-10T16:00:00Z", warmup: true),
    ]
    let rows = Muscles.hardSets(sets, today: "2026-11-12")
    let chest = row(rows, "Chest")
    #expect(chest.week == HardSetCount(sets: 2, direct: 2))
    #expect(chest.month.sets == 4 * 7 / 30.0)
    #expect(chest.month.direct == 4 * 7 / 30.0)
    let triceps = row(rows, "Triceps")
    #expect(triceps.week == HardSetCount(sets: 1, direct: 0))
    #expect(triceps.month.sets == 2 * 7 / 30.0)
    #expect(row(rows, "Quads").week == HardSetCount(sets: 0, direct: 0))
    #expect(rows.map(\.group) == Muscles.all)
  }

  @Test func theWindowMovesOnlyWhenTheDayTurns() {
    let sets = [set("2026-11-06T10:00:00Z")]
    // Late on 12.11. and 03:59 on 13.11. are both food day 12.11.: still in.
    for now in ["2026-11-12T21:00:00Z", "2026-11-13T01:59:00Z"] {
      let today = FoodDay.foodDayKey(Timestamp.parse(now)!)
      #expect(row(Muscles.hardSets(sets, today: today), "Chest").week.sets == 1)
    }
    // From 04:00 on 13.11. the 6.11. set has left the week.
    let today = FoodDay.foodDayKey(Timestamp.parse("2026-11-13T02:00:00Z")!)
    #expect(row(Muscles.hardSets(sets, today: today), "Chest").week.sets == 0)
  }

  @Test func lowUnderTen() {
    #expect(HardSetCount(sets: 9.5, direct: 9).isLow)
    #expect(!HardSetCount(sets: 10, direct: 10).isLow)
  }

  // At most one decimal (2026-11-24), by hand: 4.25 → 4.3 (a half rounds
  // up, as JS), 35/3 = 11.666… → 11.7, 11.75 → 11.8, 11.96 → 12, 0.25 → 0.3.
  @Test func setsText() {
    #expect(Muscles.setsText(4) == "4")
    #expect(Muscles.setsText(4.5) == "4.5")
    #expect(Muscles.setsText(4.25) == "4.3")
    #expect(Muscles.setsText(35 / 3.0) == "11.7")
    #expect(Muscles.setsText(11.75) == "11.8")
    #expect(Muscles.setsText(11.96) == "12")
    #expect(Muscles.setsText(0.25) == "0.3")
    #expect(Muscles.setsText(0) == "0")
  }

  /// A share other than ½ counts as its share (2026-11-24): a pulldown's
  /// set gives Back 1, Biceps ¾, Forearms ¼.
  @Test func sharesCountAsTheirShare() {
    let pulldown = Muscles.of(name: "Lat Pulldown (Cable)", muscleGroup: "Back", secondary: ["Biceps", "Forearms"])
    let sets = [TaggedSet(muscles: pulldown, isWarmup: false, date: Timestamp.parse("2026-11-12T10:00:00Z")!)]
    let rows = Muscles.hardSets(sets, today: "2026-11-12")
    #expect(row(rows, "Back").week.sets == 1)
    #expect(row(rows, "Biceps").week == HardSetCount(sets: 0.75, direct: 0))
    #expect(row(rows, "Forearms").week.sets == 0.25)
    #expect(Muscles.text(pulldown) == "Back + ¾ Biceps, ¼ Forearms")
  }

  /// Own shares replace the list's; a muscle with no share of its own
  /// counts ½; shares for a muscle not in the list are dropped.
  @Test func ownSharesReplaceTheLists() {
    let own = Muscles.of(
      name: "Lat Pulldown (Cable)", muscleGroup: "Back", secondary: ["Biceps", "Forearms"],
      shares: ["Forearms": 0.75, "Chest": 0.25])
    #expect(own.share("Biceps") == 0.5 && own.share("Forearms") == 0.75 && own.shares["Chest"] == nil)
    #expect(Muscles.text(own) == "Back + ¾ Forearms, ½ Biceps")
    // An unlisted name: ½ each.
    let mine = Muscles.of(name: "My Pulldown", muscleGroup: "Back", secondary: ["Biceps"])
    #expect(mine.share("Biceps") == 0.5 && Muscles.text(mine) == "Back + ½ Biceps")
  }

  /// A full set for a second muscle (2026-11-26, by hand in decisions.md):
  /// walking lunges, 3 working sets of Quads 1, Glutes 1, Hamstrings ¾ →
  /// Quads 3 × 1 = 3 (3 direct), Glutes 3 × 1 = 3 (3 direct), Hamstrings
  /// 3 × 0.75 = 2.25 (none direct); the warm-up counts nothing.
  @Test func aFullSetForASecondMuscle() {
    let lunges = Muscles.of(
      name: "Walking Lunge (Dumbbell)", muscleGroup: "Quads", secondary: ["Glutes", "Hamstrings"],
      shares: ["Glutes": 1, "Hamstrings": 0.75])
    let at = Timestamp.parse("2026-11-12T10:00:00Z")!
    let sets = (0..<3).map { _ in TaggedSet(muscles: lunges, isWarmup: false, date: at) }
      + [TaggedSet(muscles: lunges, isWarmup: true, date: at)]
    let rows = Muscles.hardSets(sets, today: "2026-11-12")
    #expect(row(rows, "Quads").week == HardSetCount(sets: 3, direct: 3))
    #expect(row(rows, "Glutes").week == HardSetCount(sets: 3, direct: 3))
    #expect(row(rows, "Hamstrings").week == HardSetCount(sets: 2.25, direct: 0))
    #expect(Muscles.text(lunges) == "Quads, Glutes + ¾ Hamstrings")
    #expect(lunges.full == ["Quads", "Glutes"])
  }

  /// The text: full muscles before the +, in the order picked; nothing
  /// partial, no +.
  @Test func theTextWithFullMuscles() {
    let full = ExerciseMuscles(primary: "Quads", secondary: ["Glutes"], shares: ["Glutes": 1])
    #expect(Muscles.text(full) == "Quads, Glutes")
    let mixed = ExerciseMuscles(
      primary: "Back", secondary: ["Rear delts", "Biceps", "Forearms"], shares: ["Biceps": 1, "Forearms": 0.25])
    #expect(Muscles.text(mixed) == "Back, Biceps + ½ Rear delts, ¼ Forearms")
  }
}

/// Abs (5a, 2026-11-26): last in the list, guessed only from ab names, and
/// no other movement credits them.
@Suite struct AbsTests {
  @Test func lastInTheList() {
    #expect(Muscles.all.last == "Abs" && Muscles.all.count == 13)
  }

  @Test func guessedFromAbNamesOnly() {
    for name in [
      "Crunch", "Cable Crunch", "Sit-up", "Decline Sit Up", "Situps", "Hanging Leg Raise", "Hanging Knee Raise",
      "Ab Wheel Rollout", "Barbell Roll-out", "Plank", "Russian Twist",
    ] {
      #expect(Muscles.guess(name) == ExerciseMuscles(primary: "Abs", secondary: []), "\(name)")
    }
    #expect(Muscles.guess("Single Leg Calf Raise").primary == "Calves")
    #expect(Muscles.guess("Lateral Raise").primary == "Side delts")
  }

  /// Off by default in Hard sets per muscle (2026-11-26, by hand in
  /// decisions.md): 3 bench sets (Chest, ½ Triceps, ½ Front delts) and 3
  /// crunches → Chest 3, Triceps 1.5, Front delts 1.5, Abs 3; with nothing
  /// kept Abs is left out and the other 12 keep their order.
  @Test func offInHardSetsUntilSwitchedOn() {
    let at = Timestamp.parse("2026-11-12T10:00:00Z")!
    let press = Muscles.of(name: "Bench Press (Barbell)", muscleGroup: "Chest", secondary: ["Triceps", "Front delts"])
    let crunch = Muscles.of(name: "Crunch", muscleGroup: "Abs", secondary: [])
    let sets = (0..<3).flatMap { _ in
      [TaggedSet(muscles: press, isWarmup: false, date: at), TaggedSet(muscles: crunch, isWarmup: false, date: at)]
    }
    let rows = Muscles.hardSets(sets, today: "2026-11-12")
    #expect(row(rows, "Chest").week.sets == 3 && row(rows, "Triceps").week.sets == 1.5)
    #expect(row(rows, "Front delts").week.sets == 1.5 && row(rows, "Abs").week.sets == 3)
    let off = Muscles.hardSetsOff(saved: nil)
    #expect(off == ["Abs"])
    #expect(Muscles.shown(rows, off: off).map(\.group) == Array(Muscles.all.dropLast()))
    // Switched on: an empty list kept, so all 13.
    #expect(Muscles.shown(rows, off: Muscles.hardSetsOff(saved: [])).map(\.group) == Muscles.all)
  }

  @Test func aKeptNameTheAppNoLongerHasIsDropped() {
    #expect(Muscles.hardSetsOff(saved: ["Calves", "Neck"]) == ["Calves"])
  }

  @Test func theLastMuscleOnStaysOn() {
    let allButChest = Set(Muscles.all.filter { $0 != "Chest" })
    #expect(Muscles.isLastOn("Chest", off: allButChest))
    #expect(!Muscles.isLastOn("Back", off: allButChest))
    #expect(!Muscles.isLastOn("Chest", off: ["Abs"]))
  }

  @Test func onlyTheAbMovementsCreditAbs() {
    let abs = ExerciseCatalog.movements.filter { $0.primary == "Abs" }
    #expect(abs.map(\.name) == ["Crunch", "Hanging Leg Raise", "Ab Wheel Rollout"])
    #expect(abs.first?.equipment == ["Bodyweight", "Cable", "Machine"])
    #expect(!ExerciseCatalog.movements.contains { $0.secondary.contains("Abs") })
  }
}

/// The muscle chips (4a, 2026-11-26): "Muscles trained (1 set each)" takes
/// several, the first is the main one; the ¾, ½ and ¼ groups leave the full
/// ones out.
@Suite struct MusclePickerTests {
  private let squat = ExerciseMuscles(primary: "Quads", secondary: ["Glutes", "Hamstrings"], shares: ["Glutes": 0.75])

  @Test func aFullChipAddsAfterTheMainOne() {
    let next = squat.togglingFull("Calves")
    #expect(next.primary == "Quads" && next.full == ["Quads", "Calves"])
    #expect(next.share("Glutes") == 0.75 && next.share("Hamstrings") == 0.5)
    // A partial one moves up to a full set.
    let glutes = squat.togglingFull("Glutes")
    #expect(glutes.full == ["Quads", "Glutes"] && glutes.secondary == ["Glutes", "Hamstrings"])
  }

  @Test func theMainOneOffPromotesTheNextFullOne() {
    let three = squat.togglingFull("Glutes").togglingFull("Calves")
    let next = three.togglingFull("Quads")
    #expect(next.primary == "Glutes" && next.full == ["Glutes", "Calves"])
    #expect(next.secondary == ["Hamstrings", "Calves"] && next.share("Hamstrings") == 0.5)
    #expect(next.shares["Glutes"] == nil)
    // A full one that isn't the main one just goes.
    #expect(three.togglingFull("Glutes").full == ["Quads", "Calves"])
  }

  @Test func theLastFullOneStaysOn() {
    #expect(squat.togglingFull("Quads") == squat)
  }

  @Test func aPartialChipMovesBetweenGroups() {
    let half = squat.toggling("Glutes", share: 0.5)
    #expect(half.share("Glutes") == 0.5 && half.secondary == ["Glutes", "Hamstrings"])
    #expect(squat.toggling("Glutes", share: 0.75).secondary == ["Hamstrings"])
    #expect(squat.toggling("Calves", share: 0.25).share("Calves") == 0.25)
  }
}
