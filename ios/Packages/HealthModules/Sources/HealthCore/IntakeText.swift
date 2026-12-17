// A counted log's words on Taken today, the night's list and the night
// summary. Its own file: Substances.swift is over 400 lines.
extension Intake {
  /// "6", "1.5": a log's mg read back as its strength was typed, a whole
  /// number without a decimal (the 2026-11-28 fault: "6.0 mg").
  public static func mgText(_ mg: Double) -> String { LoggedInput.strengthText(mg) }

  /// A counted log's line on Taken today and the night's list: "1 pouch, 6 mg".
  public static func countDetail(dose: Double, unit: String, mg: Double?) -> String {
    "\(Format.kg(dose)) \(unit)\(mg.map { ", \(mgText($0)) mg" } ?? "")"
  }
}
