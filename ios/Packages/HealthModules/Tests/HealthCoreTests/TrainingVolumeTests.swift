// Insights → Train → Training volume (2026-11-16): the 30-day weekly
// average per muscle, split by the 10–20 band. Specimen only, so no web fixture.
import Testing

@testable import HealthCore

private func hard(_ group: String, _ month: Double) -> MuscleHardSets {
  MuscleHardSets(group: group, week: HardSetCount(sets: 0, direct: 0), month: HardSetCount(sets: month, direct: 0))
}

@Suite struct TrainingVolumeTests {
  @Test func splitByTheBand() {
    let v = Muscles.volume([
      hard("Chest", 12), hard("Back", 25), hard("Biceps", 9.9), hard("Calves", 0), hard("Quads", 20),
      hard("Glutes", 10), hard("Triceps", 21), hard("Forearms", 4.5),
    ])
    #expect(v.under.map(\.muscle) == ["Calves", "Forearms", "Biceps"])
    // 10 and 20 are on track: the band is inclusive at both ends.
    #expect(v.onTrack.map(\.muscle) == ["Chest", "Quads", "Glutes"])
    #expect(v.over.map(\.muscle) == ["Back", "Triceps"])
    #expect(!v.isEmpty)
  }

  /// Switched-off muscles leave every group; sets only for them leave the
  /// rest at 0, and the whole volume still isn't empty (2026-11-26).
  @Test func leavingOutSwitchedOffMuscles() {
    let v = Muscles.volume([hard("Chest", 12), hard("Abs", 25), hard("Calves", 0), hard("Quads", 4)])
    let shown = v.leavingOut(["Abs", "Quads"])
    #expect(shown.under.map(\.muscle) == ["Calves"])
    #expect(shown.onTrack.map(\.muscle) == ["Chest"] && shown.over.isEmpty)
    let onlyAbs = Muscles.volume([hard("Chest", 0), hard("Abs", 3)])
    #expect(!onlyAbs.isEmpty && onlyAbs.leavingOut(["Abs"]).under.map(\.sets) == [0])
  }

  @Test func noSetsIsEmpty() {
    let v = Muscles.volume(Muscles.all.map { hard($0, 0) })
    #expect(v.isEmpty)
    #expect(v.under.count == Muscles.all.count)
  }
}
