import Foundation

/// What an app start opens (docs/decisions.md 2026-11-27 "Demo-only build").
/// A build with no server settings is the public demo: it has no account and
/// no data of its own, so it always opens the demo.
public enum AppStart: Equatable, Sendable {
  case demo, account, noAccount, firstScreen

  public static func choose(hasServer: Bool, demoKept: Bool, hasSavedUser: Bool, noAccountChosen: Bool) -> AppStart {
    if !hasServer || demoKept { return .demo }
    if hasSavedUser { return .account }
    return noAccountChosen ? .noAccount : .firstScreen
  }

  // MARK: - The phone's data won't open (docs/audit-save-failures-plan.md step 4, answer 6a)

  /// What was on screen when opening the phone's data failed: no data (the
  /// first screen, an app start, the demo being made), data still open, or
  /// data whose session was already closed (sign-out, a restore, leaving the demo).
  public enum Shown: Sendable { case nothing, data, closedData }

  public enum AfterOpenFailure: Equatable, Sendable {
    /// iOS's full-screen message "The app couldn't open its data." with this
    /// reason in grey and Try again.
    case screen(reason: String)
    /// Signed out again, this line under the Sign in form.
    case signInLine(String)
  }

  public static let openFailedTitle = "The app couldn't open its data."

  /// Signing in keeps what was showing (the first screen, or the data
  /// without an account under Settings), so it only says why under the form.
  /// A closed session can't be shown again, so after one the screen always
  /// shows: a failure is never hidden behind stale data.
  public static func afterOpenFailure(signingIn: Bool, shown: Shown, reason: String) -> AfterOpenFailure {
    if signingIn && shown != .closedData {
      return .signInLine(FailureLine.text("Couldn't open this phone's data", reason: reason))
    }
    let sentence = FailureLine.sentence(reason)
    return .screen(reason: sentence.prefix(1).uppercased() + sentence.dropFirst())
  }
}
