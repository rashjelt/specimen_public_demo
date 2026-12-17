// A supplement's edit card, "One dose contains" (2026-11-26): a switch,
// Several ingredients, picks which of the two inputs counts: the strength
// (off) or the pasted label (on). Nothing of the switch is saved: it starts
// from what the item has.
import Foundation

public enum SupplementContents {
  /// The switch as the card opens: on when the item has label contents,
  /// which is content its name and strength alone wouldn't give.
  public static func startsSeveral(name: String, strength: Double?, unit: String?, content: [Micro]) -> Bool {
    !content.isEmpty && content != Intake.supplementContent(name: name, strength: strength, unit: unit)
  }

  /// The label text that counts: the box's while the switch is on. Off, a
  /// label typed earlier isn't saved (the strength is the content again).
  public static func countingLabel(several: Bool, text: String) -> String {
    several ? text : ""
  }

  /// The strength Affects sleep's "Late:" line is worked out from: none
  /// while the switch is on, since no one ingredient's strength is the dose.
  /// The typed strength itself is saved either way.
  public static func lateStrength(several: Bool, strength: Double?, unit: String) -> (amount: Double, unit: String)? {
    several ? nil : strength.map { ($0, unit) }
  }
}
