// What an app start opens. The expected rows are the table in
// docs/decisions.md, 2026-11-27 "Demo-only build".
import Testing

@testable import HealthCore

@Suite struct AppStartTests {
  private func start(server: Bool, demo: Bool = false, user: Bool = false, none: Bool = false) -> AppStart {
    AppStart.choose(hasServer: server, demoKept: demo, hasSavedUser: user, noAccountChosen: none)
  }

  @Test func noServerIsAlwaysTheDemo() {
    #expect(start(server: false) == .demo)
    // Data saved without an account by an older build doesn't open any more.
    #expect(start(server: false, none: true) == .demo)
    #expect(start(server: false, demo: true) == .demo)
  }

  @Test func withServerAsBefore() {
    #expect(start(server: true) == .firstScreen)
    #expect(start(server: true, none: true) == .noAccount)
    #expect(start(server: true, user: true) == .account)
    #expect(start(server: true, user: true, none: true) == .account)
    #expect(start(server: true, demo: true, user: true, none: true) == .demo)
  }

  // The phone's data won't open (docs/audit-save-failures-plan.md step 4,
  // answer 6a). Expected texts are the plan's approved wording, by hand.
  private let reason = "SQLite error 14: unable to open database file"

  @Test func signingInGetsTheLineUnderTheForm() {
    let line = AppStart.AfterOpenFailure.signInLine("Couldn't open this phone's data: SQLite error 14: unable to open database file.")
    // From the first screen, and from Settings over the data without an account.
    #expect(AppStart.afterOpenFailure(signingIn: true, shown: .nothing, reason: reason) == line)
    #expect(AppStart.afterOpenFailure(signingIn: true, shown: .data, reason: reason) == line)
  }

  @Test func everythingElseGetsTheScreen() {
    let screen = AppStart.AfterOpenFailure.screen(reason: "SQLite error 14: unable to open database file.")
    // App start, Use without an account from the first screen.
    #expect(AppStart.afterOpenFailure(signingIn: false, shown: .nothing, reason: reason) == screen)
    // The recovery code's Cancel over the account's data.
    #expect(AppStart.afterOpenFailure(signingIn: false, shown: .data, reason: reason) == screen)
    // Sign-out, a restore from Settings, leaving the demo.
    #expect(AppStart.afterOpenFailure(signingIn: false, shown: .closedData, reason: reason) == screen)
  }

  @Test func aClosedSessionAlwaysGetsTheScreen() {
    // A cloud restore on an empty phone, from the Sign in form: its session was closed.
    #expect(
      AppStart.afterOpenFailure(signingIn: true, shown: .closedData, reason: reason)
        == .screen(reason: "SQLite error 14: unable to open database file."))
  }

  @Test func theReasonReadsAsASentence() {
    #expect(AppStart.afterOpenFailure(signingIn: false, shown: .nothing, reason: "the file is locked.") == .screen(reason: "The file is locked."))
    #expect(
      AppStart.afterOpenFailure(signingIn: true, shown: .nothing, reason: "The file is locked.")
        == .signInLine("Couldn't open this phone's data: the file is locked."))
    #expect(AppStart.afterOpenFailure(signingIn: false, shown: .nothing, reason: "  ") == .screen(reason: ""))
    // No reason: no dangling colon.
    #expect(AppStart.afterOpenFailure(signingIn: true, shown: .nothing, reason: "") == .signInLine("Couldn't open this phone's data."))
  }
}
