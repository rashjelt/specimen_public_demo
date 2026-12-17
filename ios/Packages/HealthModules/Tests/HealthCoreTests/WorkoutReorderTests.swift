// A workout's Reorder (2026-11-12): the list after a drag, as SwiftUI's
// onMove gives it, and the template's order it would carry over.
import Foundation
import Testing

@testable import HealthCore

@Suite struct WorkoutReorderTests {
  @Test func aDragMovesAsOnMoveDoes() {
    let ids = ["a", "b", "c", "d"]
    // Down: `to` counts places before the move.
    #expect(SessionSets.moved(ids, from: [0], to: 3) == ["b", "c", "a", "d"])
    #expect(SessionSets.moved(ids, from: [0], to: 4) == ["b", "c", "d", "a"])
    // Up.
    #expect(SessionSets.moved(ids, from: [3], to: 0) == ["d", "a", "b", "c"])
    #expect(SessionSets.moved(ids, from: [2], to: 1) == ["a", "c", "b", "d"])
    // In place, and several at once.
    #expect(SessionSets.moved(ids, from: [1], to: 1) == ids)
    #expect(SessionSets.moved(ids, from: [1], to: 2) == ids)
    #expect(SessionSets.moved(ids, from: [0, 2], to: 4) == ["b", "d", "a", "c"])
    // Out of range is ignored, never a crash.
    #expect(SessionSets.moved(ids, from: [9], to: 0) == ids)
    #expect(SessionSets.moved(ids, from: [0], to: 99) == ["b", "c", "d", "a"])
    #expect(SessionSets.moved([], from: [0], to: 0) == [])
  }

  @Test func theTemplateTakesTheWorkoutsOrder() {
    let template = ["a", "b", "c"]
    // Same order: nothing to ask.
    #expect(SessionSets.templateOrder(workout: ["a", "b", "c"], template: template) == template)
    #expect(SessionSets.templateOrder(workout: ["c", "a", "b"], template: template) == ["c", "a", "b"])
    // Exercises not on the template don't count.
    #expect(SessionSets.templateOrder(workout: ["x", "a", "b", "c"], template: template) == template)
    #expect(SessionSets.templateOrder(workout: ["b", "x", "a"], template: template) == ["b", "a", "c"])
    // One not in this workout keeps its place; the others swap around it.
    #expect(SessionSets.templateOrder(workout: ["c", "a"], template: template) == ["c", "b", "a"])
    #expect(SessionSets.templateOrder(workout: ["c", "a"], template: ["a", "b", "c", "d"]) == ["c", "b", "a", "d"])
    // No template, or none of it in the workout.
    #expect(SessionSets.templateOrder(workout: ["a"], template: []) == [])
    #expect(SessionSets.templateOrder(workout: ["x", "y"], template: template) == template)
  }
}
