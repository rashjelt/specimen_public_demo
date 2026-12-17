// Delete all's pending mark (docs/audit-delete-all-plan.md step 2), through
// `DeleteAll.serverPart`, the order `SupabaseRemote.deleteAccount` runs: the
// token kept before the send, cleared only when nothing left the phone or
// the server's part is settled; a refused renewal settled by the server.
import Foundation
import HealthCore
import Testing

@testable import HealthData

@Suite struct DeleteAllPendingTests {
  struct AuthRefused: Error {}

  @Test func offlineFirstTryKeepsNothing() async {
    let kept = Kept()
    await #expect(throws: DeleteAll.NotSent(reason: .offline)) {
      try await part(kept, send: { _ in throw URLError(.notConnectedToInternet) })
    }
    #expect(kept["a"] == nil)
  }

  @Test func theTokenIsKeptBeforeItsSent() async throws {
    let kept = Kept()
    let seen = Box()
    try await part(kept, send: { _ in seen.value = kept["a"] })
    #expect(seen.value == "t1")
    // Done: cleared.
    #expect(kept["a"] == nil)
  }

  @Test func aKeychainThatCantKeepItSendsNothing() async {
    let kept = Kept()
    kept.failSave = true
    let sends = Counter()
    await #expect(throws: DeleteAll.NotSent(reason: .keepFailed)) { try await part(kept, send: { _ in }, sends: sends) }
    #expect(sends.value == 0)
  }

  /// A send cut off leaves the mark; the next try's renewal is refused and the server says.
  @Test func aSendCutOffThenARefusedRenewal() async throws {
    for (answer, expected) in [(true as Bool?, DeleteAll.Outcome.done), (false, .signInAgain), (nil, .unfinished)] {
      let kept = Kept()
      let first = await DeleteAll.run(server: { try await part(kept, send: { _ in throw URLError(.timedOut) }) }) { [] }
      #expect(first == .unfinished)
      #expect(kept["a"] == "t1")
      var phone = false
      let sends = Counter()
      let second = await DeleteAll.run(server: {
        try await part(kept, token: { throw AuthRefused() }, send: { _ in }, gone: answer, sends: sends)
      }) {
        phone = true
        return []
      }
      #expect(second == expected)
      #expect(sends.value == 0)
      #expect(phone == (expected == .done))
      // Cleared only once the server said it's gone.
      #expect((kept["a"] == nil) == (expected == .done))
    }
  }

  /// A 500 or an unreachable server after the send: the mark stays, unfinished.
  @Test func aServerErrorKeepsTheMark() async {
    for error in [CloudHTTPError(status: 500) as Error, URLError(.timedOut)] {
      let kept = Kept()
      let outcome = await DeleteAll.run(server: { try await part(kept, send: { _ in throw error }) }) { [] }
      #expect(outcome == .unfinished)
      #expect(kept["a"] == "t1")
    }
  }

  /// No kept token and a refused renewal: nothing was sent from this phone.
  @Test func noKeptTokenIsNotSent() async {
    let kept = Kept()
    let outcome = await DeleteAll.run(server: { try await part(kept, token: { throw AuthRefused() }, send: { _ in }, gone: true) }) {
      []
    }
    #expect(outcome == .failed(.refused))
  }

  /// A delete kept from an earlier tap: offline now isn't "nothing deleted",
  /// and the newer token is the one kept.
  @Test func anEarlierSendMakesOfflineUnfinished() async throws {
    let kept = Kept()
    try kept.pending.save("a", "t0")
    let outcome = await DeleteAll.run(server: { try await part(kept, send: { _ in throw URLError(.notConnectedToInternet) }) }) {
      []
    }
    #expect(outcome == .unfinished)
    #expect(kept["a"] == "t1")
  }

  private func part(
    _ kept: Kept, token: @escaping @Sendable () throws -> String = { "t1" }, send: @escaping @Sendable (String) throws -> Void,
    gone: Bool? = false, sends: Counter = Counter()
  ) async throws {
    try await DeleteAll.serverPart(
      account: "a", pending: kept.pending, token: { try token() },
      send: {
        sends.add()
        try send($0)
      }, accountGone: { _ in gone }, wait: { _ in })
  }
}

/// An in-memory stand-in for the Keychain item.
private final class Kept: @unchecked Sendable {
  private let lock = NSLock()
  private var items: [String: String] = [:]
  var failSave = false
  subscript(account: String) -> String? { lock.withLock { items[account] } }
  var pending: DeleteAll.Pending {
    DeleteAll.Pending(
      load: { a in self.lock.withLock { self.items[a] } },
      save: { a, t in
        if self.failSave { throw KeychainError(status: -1) }
        self.lock.withLock { self.items[a] = t }
      },
      clear: { a in _ = self.lock.withLock { self.items.removeValue(forKey: a) } })
  }
}

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var n = 0
  var value: Int { lock.withLock { n } }
  func add() { lock.withLock { n += 1 } }
}

private final class Box: @unchecked Sendable {
  private let lock = NSLock()
  private var v: String?
  var value: String? {
    get { lock.withLock { v } }
    set { lock.withLock { v = newValue } }
  }
}
