// Small silent failures (docs/audit-save-failures-plan.md step 6, answers
// 10a and 11a). Expected texts are the plan's approved wording, by hand.
import Testing

@testable import HealthCore

@Suite struct FailureLinesTests {
  @Test func aReadoutThatStopsBeforeAnyValueSaysSo() {
    #expect(ReadoutFailure.showsLine(hadValue: false, cancelled: false))
    #expect(ReadoutFailure.text == "Couldn't read this from the phone's data.")
  }

  @Test func aReadoutThatStopsAfterAValueKeepsIt() {
    #expect(!ReadoutFailure.showsLine(hadValue: true, cancelled: false))
  }

  @Test func leavingTheScreenIsNoFailure() {
    // The task is cancelled when its view goes: never the line.
    #expect(!ReadoutFailure.showsLine(hadValue: false, cancelled: true))
    #expect(!ReadoutFailure.showsLine(hadValue: true, cancelled: true))
  }

  @Test func theFolderAndOuraLines() {
    #expect(
      FailureLine.text("Couldn't use that folder", reason: "The file “Backups” couldn't be opened.")
        == "Couldn't use that folder: the file “Backups” couldn't be opened.")
    #expect(
      FailureLine.text("Connected, but the phone couldn't keep it", reason: "SQLite error 8: attempt to write a readonly database")
        == "Connected, but the phone couldn't keep it: SQLite error 8: attempt to write a readonly database.")
    #expect(FailureLine.text("Couldn't use that folder", reason: " ") == "Couldn't use that folder.")
  }
}
