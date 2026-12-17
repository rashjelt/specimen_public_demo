// Substances' Edit mode (2026-11-19): + Add and × on a supplement's lists,
// and the section order kept on the phone.
import Foundation
import HealthCore
import Testing

struct SubstancesLayoutTests {
  @Test func addingKeepsTheOtherList() {
    #expect(Routine.adding(.pm, to: "am", daily: false) == .both)
    #expect(Routine.adding(.asNeeded, to: "am", daily: false) == .am)
    #expect(Routine.adding(Placement.none, to: "pm", daily: false) == .pm)
    #expect(Routine.adding(.am, to: "pm", daily: false) == .both)
    #expect(Routine.adding(Placement.none, to: "asNeeded", daily: false) == .asNeeded)
    // One Daily list: no PM to keep.
    #expect(Routine.adding(.pm, to: "am", daily: true) == .am)
  }

  @Test func removingNeverDeletes() {
    #expect(Routine.removing(.both, from: "am", daily: false) == .pm)
    #expect(Routine.removing(.both, from: "pm", daily: false) == .am)
    #expect(Routine.removing(.am, from: "am", daily: false) == .asNeeded)
    #expect(Routine.removing(.pm, from: "pm", daily: false) == .asNeeded)
    // Off As needed: No list, still in the Library.
    #expect(Routine.removing(.asNeeded, from: "asNeeded", daily: false) == Placement.none)
    // Daily: the hidden PM list doesn't keep it.
    #expect(Routine.removing(.both, from: "am", daily: true) == .asNeeded)
    // Not on that list: unchanged.
    #expect(Routine.removing(.pm, from: "am", daily: false) == .pm)
  }

  @Test func savedOrder() {
    #expect(SubstancesLayout.order("") == SubstancesLayout.defaults)
    // The user's default order (2026-12-15).
    #expect(
      SubstancesLayout.defaults
        == ["am", "pm", "caffeine", "nicotine", "alcohol", "asNeeded", "taken", "schedule"])
    // Unknown and repeated keys dropped; missing ones at their default place.
    #expect(
      SubstancesLayout.order("caffeine,am,bogus,am")
        == ["caffeine", "nicotine", "alcohol", "asNeeded", "taken", "schedule", "am", "pm"])
    #expect(SubstancesLayout.order("schedule,caffeine") == ["am", "pm", "schedule", "caffeine", "nicotine", "alcohol", "asNeeded", "taken"])
    // An order saved before the new defaults is never reordered by them;
    // Night out, gone from the page, leaves it and nothing else moves.
    let old = "am,pm,asNeeded,caffeine,nicotine,alcohol,taken,schedule,nightOut"
    #expect(SubstancesLayout.text(SubstancesLayout.order(old)) == "am,pm,asNeeded,caffeine,nicotine,alcohol,taken,schedule")
    #expect(SubstancesLayout.text(SubstancesLayout.order("nightOut,schedule,am")) == "schedule,am,pm,caffeine,nicotine,alcohol,asNeeded,taken")
    let all = SubstancesLayout.defaults.reversed().map { $0 }
    #expect(SubstancesLayout.order(SubstancesLayout.text(all)) == all)
  }

  @Test func movingShownSectionsKeepsHiddenOnes() {
    let order = ["am", "pm", "asNeeded", "caffeine", "nicotine"]
    // PM hidden (one Daily list): caffeine dragged to the top of what's shown.
    let shown = ["am", "asNeeded", "caffeine", "nicotine"]
    #expect(
      SubstancesLayout.moved(order, shown: shown, from: IndexSet([2]), to: 0)
        == ["caffeine", "pm", "am", "asNeeded", "nicotine"])
    // Down: am after caffeine (onMove's `to` counts the row being moved).
    #expect(
      SubstancesLayout.moved(order, shown: shown, from: IndexSet([0]), to: 3)
        == ["asNeeded", "pm", "caffeine", "am", "nicotine"])
    #expect(SubstancesLayout.moved(order, shown: shown, from: IndexSet([1]), to: 1) == order)
  }
}
