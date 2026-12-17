// Food's bars and Today's rings turn red when more than 5 % over their
// target (a UI choice: decisions.md "2026-11-23 — Today: the week bar, the
// rings, HRV"). One number; each keeps its own comparison so its result is
// exactly the one it had.
public enum OverTarget {
  public static let factor = 1.05

  /// A ring's value ÷ target.
  public static func isOver(ratio: Double) -> Bool { ratio > factor }

  /// A bar's value against its target.
  public static func isOver(value: Double, target: Double) -> Bool { value > target * factor }
}
