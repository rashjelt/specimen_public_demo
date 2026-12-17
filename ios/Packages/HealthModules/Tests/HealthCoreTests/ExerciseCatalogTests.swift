// The built-in exercise list (2026-11-12): every entry's muscles and
// equipment are known ones, names follow the Strong style, what the user
// already has is left out, search (name and main muscle), the suggested step, and
// docs/exercise-list.md lists exactly these entries.
import Foundation
import Testing

@testable import HealthCore

@Suite struct ExerciseCatalogTests {
  @Test func everyEntryUsesKnownMusclesAndEquipment() {
    let all = ExerciseCatalog.movements
    #expect((80...110).contains(all.count))
    #expect(Set(all.map(\.name)).count == all.count)
    for m in all {
      #expect(Muscles.isMuscle(m.primary), "\(m.name): \(m.primary)")
      for s in m.secondary { #expect(Muscles.isMuscle(s) && s != m.primary, "\(m.name): \(s)") }
      // A share the server would refuse never ships in the list.
      for (s, v) in m.shares { #expect(m.secondary.contains(s) && Muscles.shareSteps.contains(v), "\(m.name): \(s)") }
      #expect(Set(m.secondary).count == m.secondary.count, "\(m.name)")
      #expect(!m.equipment.isEmpty, "\(m.name)")
      for e in m.equipment { #expect(Equipment.all.contains(e), "\(m.name): \(e)") }
      #expect(Set(m.equipment).count == m.equipment.count, "\(m.name)")
    }
    // No two variants share a stored name.
    let names = all.flatMap { m in m.equipment.map { ExerciseCatalog.key(m.name(with: $0)) } }
    #expect(Set(names).count == names.count)
  }

  @Test func namesAsStrongWritesThem() {
    let curl = ExerciseCatalog.movements.first { $0.name == "Bicep Curl" }!
    #expect(curl.name(with: "Dumbbell") == "Bicep Curl (Dumbbell)")
    #expect(curl.name(with: "EZ bar") == "Bicep Curl (EZ Bar)")
    let squat = ExerciseCatalog.movements.first { $0.name == "Squat" }!
    #expect(squat.name(with: "Smith machine") == "Squat (Smith Machine)")
    let pullUp = ExerciseCatalog.movements.first { $0.name == "Pull Up" }!
    #expect(pullUp.name(with: "Bodyweight") == "Pull Up")
    let swing = ExerciseCatalog.movements.first { $0.name == "Kettlebell Swing" }!
    #expect(swing.name(with: "Kettlebell") == "Kettlebell Swing")
  }

  @Test func whatTheUserHasIsLeftOut() {
    let owned = ["bicep  curl (dumbbell)", "Bicep Curl (Barbell)", "Bicep Curl (EZ Bar)", "Bicep Curl (Cable)", "Pull Up"]
    let missing = ExerciseCatalog.missing(owned: owned)
    let curl = missing.first { $0.movement.name == "Bicep Curl" }
    #expect(curl?.equipment == ["Machine"])
    #expect(missing.first { $0.movement.name == "Pull Up" }?.equipment == ["Machine"])
    let all = ExerciseCatalog.missing(owned: owned + ["Bicep Curl (Machine)"])
    #expect(!all.contains { $0.movement.name == "Bicep Curl" })
  }

  @Test func searchByNameOrMainMuscleOnly() {
    #expect(ExerciseCatalog.missing(owned: [], query: "hammer").map(\.movement.name) == ["Hammer Curl"])
    #expect(ExerciseCatalog.missing(owned: [], query: "calves").count == 4)
    // Main muscle only: Triceps finds the triceps movements, not Bench Press
    // (triceps secondary) or Thruster.
    let triceps = ExerciseCatalog.missing(owned: [], query: "triceps").map(\.movement.name)
    #expect(triceps.contains("Skullcrusher") && triceps.contains("Close Grip Bench Press"))
    #expect(!triceps.contains("Bench Press") && !triceps.contains("Thruster"))
    #expect(triceps.allSatisfy { n in ExerciseCatalog.movements.first { $0.name == n }!.primary == "Triceps" })
    // Equipment isn't searched: "ez bar" matches no name or muscle.
    #expect(ExerciseCatalog.missing(owned: [], query: "ez bar").isEmpty)
    #expect(ExerciseCatalog.missing(owned: [], query: "kettlebell").map(\.movement.name) == ["Kettlebell Swing"])
  }

  @Test func ownExercisesUseTheSameSearch() {
    #expect(ExerciseCatalog.matches(name: "Leg Press", primary: "Quads", query: " QUADS "))
    #expect(ExerciseCatalog.matches(name: "Leg Press", primary: "Quads", query: "leg  press"))
    #expect(ExerciseCatalog.matches(name: "Leg Press", primary: "Quads", query: ""))
    #expect(!ExerciseCatalog.matches(name: "Leg Press", primary: "Quads", query: "glutes"))
    #expect(!ExerciseCatalog.matches(name: "Leg Press", primary: "Quads", query: "machine"))
  }

  @Test func aNewEquipmentSwapsTheSuffix() {
    #expect(ExerciseCatalog.renamed("Bicep Curl (Dumbbell)", from: "Dumbbell", to: "Cable") == "Bicep Curl (Cable)")
    #expect(ExerciseCatalog.renamed("Squat (smith machine)", from: "Smith machine", to: "EZ bar") == "Squat (EZ Bar)")
    #expect(ExerciseCatalog.renamed("Pull Up (Machine)", from: "Machine", to: "Bodyweight") == "Pull Up")
    // No suffix of the old equipment: the name stays.
    #expect(ExerciseCatalog.renamed("Pull Up", from: "Bodyweight", to: "Machine") == "Pull Up")
    #expect(ExerciseCatalog.renamed("Curl", from: "Dumbbell", to: "Cable") == "Curl")
  }

  @Test func suggestedStep() {
    #expect(Equipment.step("Dumbbell") == 2)
    #expect(Equipment.step("Machine") == 5)
    #expect(Equipment.step("Cable") == 5)
    #expect(Equipment.step("Smith machine") == 5)
    #expect(Equipment.step("Barbell") == 2.5)
    #expect(Equipment.step("Kettlebell") == 2.5)
    #expect(Equipment.isDumbbell("Dumbbell") && !Equipment.isDumbbell("Kettlebell"))
  }

  /// Volume counts both dumbbells, one-arm movements too; one dumbbell held
  /// in both hands, and every other equipment, once.
  @Test func loadFactor() {
    #expect(Equipment.loadFactor(equipment: "Dumbbell", name: "Bicep Curl (Dumbbell)") == 2)
    #expect(Equipment.loadFactor(equipment: "Dumbbell", name: "One Arm Row (Dumbbell)") == 2)
    #expect(Equipment.loadFactor(equipment: "Dumbbell", name: "Goblet Squat (Dumbbell)") == 1)
    #expect(Equipment.loadFactor(equipment: "Dumbbell", name: "Pullover (Dumbbell)") == 1)
    #expect(Equipment.loadFactor(equipment: "Dumbbell", name: "Overhead Triceps Extension (Dumbbell)") == 1)
    #expect(Equipment.loadFactor(equipment: "Kettlebell", name: "Goblet Squat (Kettlebell)") == 1)
    #expect(Equipment.loadFactor(equipment: "Barbell", name: "Bench Press (Barbell)") == 1)
    let sets = [
      MetricSet(reps: 10, weightKg: 20, isWarmup: false), MetricSet(reps: 5, weightKg: 10, isWarmup: true),
    ]
    #expect(Strength.volumeLoad(sets, factor: 2) == 400)
    #expect(Strength.volumeLoad(sets) == 200)
  }

  /// 16a (2026-12-07): the grip works the forearms a quarter of a set on
  /// these 12 too.
  @Test func gripForearmsOnTheTwelve() throws {
    let names = [
      "Pendlay Row", "One Arm Row", "Seated Row", "Wide Grip Seated Row", "T Bar Row", "Chest Supported Row",
      "Inverted Row", "Rear Delt Row", "Upright Row", "Straight Arm Pulldown", "Single Leg Romanian Deadlift",
      "Stiff Leg Deadlift",
    ]
    for name in names {
      let m = try #require(ExerciseCatalog.movements.first { $0.name == name }, "\(name)")
      #expect(m.secondary.contains("Forearms") && m.muscles.share("Forearms") == 0.25, "\(name)")
    }
  }

  /// docs/exercise-list.md, between its markers, is exactly this table.
  @Test func theDocsListMatches() throws {
    let rows = ExerciseCatalog.movements.map { m in
      let also = m.secondary.map { "\($0) \(Muscles.fraction(m.muscles.share($0)))" }
      return "| \(m.name) | \(m.primary) | \(also.isEmpty ? "–" : also.joined(separator: ", ")) | \(m.equipment.joined(separator: ", ")) |"
    }
    let table = (["| Movement | Muscle (1 set) | Also works (share of a set) | Equipment |", "|---|---|---|---|"] + rows)
      .joined(separator: "\n")
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../../docs/exercise-list.md").standardized
    let doc = try String(contentsOf: url, encoding: .utf8)
    let start = try #require(doc.range(of: "<!-- list:start -->\n"))
    let end = try #require(doc.range(of: "\n<!-- list:end -->"))
    let found = String(doc[start.upperBound..<end.lowerBound])
    if found != table { print(table) }
    #expect(found == table)
  }
}
