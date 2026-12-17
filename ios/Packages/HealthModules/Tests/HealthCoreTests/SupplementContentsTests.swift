// A supplement's Several ingredients switch (2026-11-26): which input
// counts and how the switch starts. Hand cases: decisions.md 2026-11-26
// "Supplement edit card". Specimen only, so no web fixture.
import Foundation
import Testing

@testable import HealthCore

@Suite struct SupplementContentsTests {
  private let label = [
    Micros.make("Magnesium", 200, "mg"), Micros.make("Zinc", 10, "mg"), Micros.make("Vitamin B6", 2, "mg"),
  ].compactMap { $0 }

  @Test func theSwitchStartsFromWhatTheItemHas() {
    // Vitamin D 25 µg: its content is what the strength gives, so off.
    let d = Intake.supplementContent(name: "Vitamin D", strength: 25, unit: "µg")
    #expect(d.count == 1)
    #expect(!SupplementContents.startsSeveral(name: "Vitamin D", strength: 25, unit: "µg", content: d))
    // A multivitamin with three pasted lines: on, with or without a strength.
    #expect(label.count == 3)
    #expect(SupplementContents.startsSeveral(name: "Multivitamin", strength: nil, unit: nil, content: label))
    #expect(SupplementContents.startsSeveral(name: "Multivitamin", strength: 25, unit: "µg", content: label))
    // Ibuprofen 400 mg (not a nutrient) and a new item: no content, so off.
    #expect(!SupplementContents.startsSeveral(name: "Ibuprofen", strength: 400, unit: "mg", content: []))
    #expect(!SupplementContents.startsSeveral(name: "", strength: nil, unit: nil, content: []))
  }

  @Test func offALabelTypedEarlierIsNotSaved() {
    let text = "Magnesium 200 mg\nZinc 10 mg"
    #expect(SupplementContents.countingLabel(several: true, text: text) == text)
    #expect(SupplementContents.countingLabel(several: false, text: text) == "")
  }

  @Test func onTheLateLineHasNoStrength() {
    let off = SupplementContents.lateStrength(several: false, strength: 25, unit: "µg")
    #expect(off?.amount == 25 && off?.unit == "µg")
    #expect(SupplementContents.lateStrength(several: true, strength: 25, unit: "µg") == nil)
    #expect(SupplementContents.lateStrength(several: false, strength: nil, unit: "mg") == nil)
  }
}
