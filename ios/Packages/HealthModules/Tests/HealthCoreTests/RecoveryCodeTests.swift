// The recovery code (local-first plan step 2): a key survives being written
// down and typed back; a mistyped code opens nothing. And when the backups
// count as late: the Daily / Weekly file and the tabs' red line.
import Foundation
import Testing

@testable import HealthCore

@Suite struct RecoveryCodeTests {
  @Test func everyKeyComesBackFromItsCode() {
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<200 {
      let key = (0..<32).map { _ in UInt8.random(in: 0...255, using: &rng) }
      let code = RecoveryCode.code(key)
      #expect(RecoveryCode.groups(code).count == 13)
      #expect(code.split(separator: " ").allSatisfy { $0.count == 4 })
      #expect(RecoveryCode.key(code) == key)
    }
    #expect(RecoveryCode.key(RecoveryCode.code(Array(repeating: 0, count: 32))) == Array(repeating: 0, count: 32))
    #expect(RecoveryCode.key(RecoveryCode.code(Array(repeating: 255, count: 32))) == Array(repeating: 255, count: 32))
  }

  @Test func typingIsForgivingButAWrongCodeOpensNothing() {
    let key = (0..<32).map { UInt8($0 * 7 % 256) }
    let code = RecoveryCode.code(key)
    let typed = code.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "1", with: "l")
      .replacingOccurrences(of: "0", with: "o")
    #expect(RecoveryCode.key(typed) == key)
    #expect(RecoveryCode.key(String(code.dropLast())) == nil)
    #expect(RecoveryCode.key(code + "0") == nil)
    #expect(RecoveryCode.key(code.replacingOccurrences(of: code.prefix(1), with: "U")) == nil)
    // The last character carries 1 bit; its 4 spare bits must be 0.
    var chars = Array(code.filter { $0 != " " })
    chars[51] = "Z"
    #expect(RecoveryCode.key(String(chars)) == nil)
  }
}

@Suite struct BackupStatusTests {
  private func at(_ iso: String) -> Date { Timestamp.parse(iso)! }

  @Test func dailyAndWeeklyCountCalendarDays() {
    var s = BackupStatus()
    s.folder = Data([1])
    s.localAt = at("2026-11-21T20:00:00Z")  // 22:00 in Helsinki, Saturday
    s.schedule = .daily
    #expect(!s.localDue(now: at("2026-11-21T21:30:00Z")))  // 23:30 the same day
    #expect(s.localDue(now: at("2026-11-21T22:30:00Z")))  // 00:30 the next day
    s.schedule = .weekly
    #expect(!s.localDue(now: at("2026-11-27T21:00:00Z")))
    #expect(s.localDue(now: at("2026-11-28T06:00:00Z")))
    s.schedule = .off
    #expect(!s.localDue(now: at("2026-12-28T06:00:00Z")))
  }

  @Test func theTabsShowAFailureOnlyAfterADayOrAFailedAutomaticFile() {
    var s = BackupStatus()
    s.cloudAt = at("2026-11-21T08:32:00Z")
    s.cloudFailure = BackupStatus.Failure(reason: .offline, since: at("2026-11-21T09:00:00Z"))
    #expect(s.tabLine(now: at("2026-11-22T08:00:00Z")) == nil)
    #expect(s.tabLine(now: at("2026-11-22T09:00:00Z")) == "Not backed up since 21 Nov: no connection")
    #expect(s.cloudLine(now: at("2026-11-21T12:00:00Z")) == ("Not backed up since 10:32: no connection", true))
    s.cloudFailure = nil
    #expect(s.cloudLine(now: at("2026-11-22T12:00:00Z")) == ("Backed up to the cloud: 21 Nov, 10:32", false))
    s.localAt = at("2026-11-20T08:00:00Z")
    s.localFailure = BackupStatus.Failure(reason: .folderGone, since: at("2026-11-22T08:00:00Z"))
    #expect(s.tabLine(now: at("2026-11-22T09:00:00Z")) == nil)
    s.localFailure?.automatic = true
    #expect(
      s.tabLine(now: at("2026-11-22T09:00:00Z")) == "Not backed up since 20 Nov: the backup folder is gone. Choose it again.")
  }
}
