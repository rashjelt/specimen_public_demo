import Foundation

/// A readout that stopped with an error (audit-save-failures plan step 6,
/// answer 10a): the grey line shows where its content would stay missing.
public enum ReadoutFailure {
  public static let text = "Couldn't read this from the phone's data."

  /// Only when nothing came: content already shown stays (it stops
  /// updating, but isn't missing). A task cancelled because its view went
  /// away is no failure.
  public static func showsLine(hadValue: Bool, cancelled: Bool) -> Bool {
    !hadValue && !cancelled
  }
}

/// "Lead: the reason." for a failure line: iOS's error text, its first
/// letter small unless it's a word in capitals ("SQLite" stays), a full stop
/// added; with no reason, "Lead." alone.
public enum FailureLine {
  public static func text(_ lead: String, reason: String) -> String {
    let sentence = Self.sentence(reason)
    return sentence.isEmpty ? lead + "." : "\(lead): \(lowerFirst(sentence))"
  }

  /// The reason trimmed, with a full stop.
  public static func sentence(_ reason: String) -> String {
    let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || trimmed.hasSuffix(".") ? trimmed : trimmed + "."
  }

  /// "The file …" → "the file …"; a word in capitals ("SQLite") stays.
  static func lowerFirst(_ text: String) -> String {
    let chars = Array(text)
    guard chars.count > 1, chars[0].isUppercase, chars[1].isLowercase else { return text }
    return chars[0].lowercased() + String(chars.dropFirst())
  }
}
