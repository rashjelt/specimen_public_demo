// Settings → Oura's calls against a fake server and the callback URL
// (SettingsTests.swift has the Settings readout and writes).
import Foundation
import HealthCore
import Testing

@testable import HealthData

@Suite struct OuraRemoteTests {
  /// What the fake server saw, and the answers it gives in turn.
  final class Server: @unchecked Sendable {
    var requests: [URLRequest] = []
    var answers: [(Int, String)]
    var tokens: [Bool] = []
    var fail: URLError?
    init(_ answers: [(Int, String)]) { self.answers = answers }

    func remote() -> OuraRemote {
      OuraRemote(
        baseURL: RemoteConfig(url: URL(string: "https://x.supabase.co")!, anonKey: "k").ouraURL,
        token: { refresh in
          self.tokens.append(refresh)
          return refresh ? "fresh" : "old"
        },
        transport: { request in
          self.requests.append(request)
          if let fail = self.fail { throw fail }
          let (status, text) = self.answers.removeFirst()
          return (Data(text.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        })
    }
  }

  @Test func connectGivesTheAuthorizeURL() async throws {
    let server = Server([(200, #"{"url":"https://cloud.ouraring.com/oauth/authorize?x=1"}"#)])
    let url = try await server.remote().connectURL()
    #expect(url.absoluteString == "https://cloud.ouraring.com/oauth/authorize?x=1")
    let r = server.requests[0]
    #expect(r.httpMethod == "POST" && r.url?.absoluteString == "https://x.supabase.co/functions/v1/oura/connect")
    #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer old")
  }

  @Test func connectRefusesAnythingButHttps() async throws {
    let server = Server([(200, #"{"url":"specimen://oura?status=connected"}"#)])
    await #expect(throws: OuraRemoteError.unreadable) { try await server.remote().connectURL() }
  }

  @Test func statusIsDecoded() async throws {
    let server = Server([(200, #"{"configured":true,"connected":true,"missingScopes":["workout","spo2"]}"#)])
    let s = try await server.remote().status()
    #expect(s == OuraStatus(configured: true, connected: true, missingScopes: ["workout", "spo2"]))
    #expect(server.requests[0].httpMethod == "GET")
  }

  @Test func disconnect() async throws {
    let server = Server([(200, #"{"ok":true}"#)])
    try await server.remote().disconnect()
    #expect(server.requests[0].url?.path == "/functions/v1/oura/disconnect" && server.requests[0].httpMethod == "POST")
  }

  /// Step 5: the phone's own Oura fetch asks for the access token; no
  /// connection and Oura's refusal are answers, not errors.
  @Test func theTokenAndItsAnswers() async throws {
    let server = Server([
      (200, #"{"accessToken":"oura-1"}"#),
      (404, #"{"status":"not_connected","error":"Oura is not connected"}"#),
      (409, #"{"status":"reconnect","error":"Oura needs to be reconnected (x)"}"#),
      (500, #"{"error":"boom"}"#),
    ])
    let remote = server.remote()
    #expect(try await remote.ouraToken() == .token("oura-1"))
    #expect(try await remote.ouraToken() == .notConnected)
    #expect(try await remote.ouraToken() == .reconnect("Oura needs to be reconnected (x)"))
    await #expect(throws: OuraRemoteError.server("boom")) { try await remote.ouraToken() }
    #expect(server.requests[0].httpMethod == "POST" && server.requests[0].url?.path == "/functions/v1/oura/token")
  }

  @Test func theServersErrorIsTheMessage() async throws {
    let server = Server([(400, #"{"error":"Oura isn't set up on the server."}"#), (502, "<html>")])
    let remote = server.remote()
    await #expect(throws: OuraRemoteError.server("Oura isn't set up on the server.")) { try await remote.status() }
    await #expect(throws: OuraRemoteError.server("Server answered 502")) { try await remote.status() }
    #expect(OuraRemoteError.server("Oura isn't set up on the server.").localizedDescription == "Oura isn't set up on the server.")
  }

  @Test func noAnswerIsOffline() async throws {
    let server = Server([])
    server.fail = URLError(.notConnectedToInternet)
    await #expect(throws: OuraRemoteError.offline) { try await server.remote().ouraToken() }
    #expect(OuraRemoteError.offline.description.contains("No answer"))
  }

  @Test func anExpiredTokenIsRefreshedOnce() async throws {
    let server = Server([(401, #"{"error":"Not signed in"}"#), (200, #"{"accessToken":"a"}"#)])
    #expect(try await server.remote().ouraToken() == .token("a"))
    #expect(server.tokens == [false, true])
    #expect(server.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer fresh")
    // Still 401 after the refresh: the server's message.
    let again = Server([(401, #"{"error":"Not signed in"}"#), (401, #"{"error":"Not signed in"}"#)])
    await #expect(throws: OuraRemoteError.server("Not signed in")) { try await again.remote().status() }
  }

  @Test func wrongJSONIsUnreadable() async throws {
    let server = Server([(200, "{}")])
    await #expect(throws: OuraRemoteError.unreadable) { try await server.remote().status() }
  }

  /// Step 3 of the web removal: the Oura calls go to the project's Edge
  /// Function, not a separate web address.
  @Test func theOuraCallsGoToTheEdgeFunction() {
    let config = RemoteConfig(url: URL(string: "https://x.supabase.co")!, anonKey: "k")
    #expect(config.ouraURL.absoluteString == "https://x.supabase.co/functions/v1/oura")
    #expect(SupabaseRemote(config).oura().baseURL == config.ouraURL)
  }
}

@Suite struct OuraCallbackTests {
  private func parse(_ s: String) -> OuraCallback? { OuraCallback.parse(URL(string: s)!) }

  @Test func readsTheThreeEndings() {
    #expect(parse("specimen://oura?status=connected") == .connected)
    #expect(parse("specimen://oura?status=sync_failed&message=Oura%20said%20no") == .syncFailed(message: "Oura said no"))
    #expect(parse("specimen://oura?status=error&message=Access%20denied") == .error(message: "Access denied"))
    #expect(parse("specimen://oura/?status=connected") == .connected)
    #expect(parse("SPECIMEN://OURA?status=connected") == .connected)
  }

  @Test func missingMessagesGetATextAndUnknownStatusIsAnError() {
    #expect(parse("specimen://oura?status=sync_failed") == .syncFailed(message: OuraCallback.syncFailedText))
    #expect(parse("specimen://oura?status=error&message=") == .error(message: OuraCallback.errorText))
    #expect(parse("specimen://oura") == .error(message: OuraCallback.errorText))
    #expect(parse("specimen://oura?status=other") == .error(message: OuraCallback.errorText))
  }

  @Test func otherURLsAreNotOurs() {
    #expect(parse("https://oura?status=connected") == nil)
    #expect(parse("specimen://food?status=connected") == nil)
  }

  @Test func plusAndSpecialCharactersInTheMessage() {
    #expect(parse("specimen://oura?status=error&message=a%26b%3Dc") == .error(message: "a&b=c"))
  }
}
