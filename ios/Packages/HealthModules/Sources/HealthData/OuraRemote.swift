// Oura's sign-in from the phone (step 8a). The Oura OAuth flow and its
// tokens stay on the server, the Supabase Edge Function `oura`; the phone
// asks it with its Supabase access token as a bearer:
//
//   POST oura/connect     → { url }       open it in ASWebAuthenticationSession
//   GET  oura/status      → { configured, connected, missingScopes }
//   POST oura/disconnect  → { ok: true }
//   POST oura/token       → { accessToken } for the phone's own fetch from
//                            Oura (local-first step 5, OuraFetch.swift);
//                            404 not connected, 409 reconnect
//
// Online only. An error answer is `{ error }` with a non-2xx status.
import Foundation
import Supabase

/// What the Oura calls can fail with; `description` is the text to show.
public enum OuraRemoteError: Error, Equatable, LocalizedError, CustomStringConvertible, Sendable {
  /// No answer: offline, or the server didn't respond.
  case offline
  /// The server's own message (`{ error }`), or its status.
  case server(String)
  /// The answer wasn't the expected JSON.
  case unreadable

  public var description: String {
    switch self {
    case .offline: "No answer from the server. Check the connection and try again."
    case .server(let message): message
    case .unreadable: "The server's answer wasn't understood."
    }
  }

  public var errorDescription: String? { description }
}

/// GET oura/status.
public struct OuraStatus: Sendable, Equatable, Decodable {
  /// The server has Oura's client id and secret.
  public let configured: Bool
  public let connected: Bool
  /// Scopes the connection lacks (Oura's portal lists what the app asks for).
  public let missingScopes: [String]

  public init(configured: Bool, connected: Bool, missingScopes: [String]) {
    self.configured = configured
    self.connected = connected
    self.missingScopes = missingScopes
  }
}

/// POST oura/token.
public enum OuraTokenAnswer: Sendable, Equatable {
  case token(String)
  /// The server has no Oura connection for this account.
  case notConnected
  /// Oura refused the stored sign-in: the server's message.
  case reconnect(String)
}

/// How the browser session ends: the callback sends the phone back to
/// `specimen://oura?status=connected|sync_failed|error&message=…`.
public enum OuraCallback: Sendable, Equatable {
  case connected
  /// Connected, but the first sync didn't work.
  case syncFailed(message: String)
  case error(message: String)

  /// The URL scheme the app registers, and the host the server sends to.
  public static let scheme = "specimen"
  public static let host = "oura"

  static let syncFailedText = "Oura is connected, but the first sync didn't work. Try Sync now."
  static let errorText = "Couldn't connect Oura."

  /// nil for any other URL.
  public static func parse(_ url: URL) -> OuraCallback? {
    guard url.scheme?.lowercased() == scheme, url.host?.lowercased() == host else { return nil }
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? {
      items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
    }
    switch value("status") {
    case "connected": return .connected
    case "sync_failed": return .syncFailed(message: value("message") ?? syncFailedText)
    default: return .error(message: value("message") ?? errorText)
    }
  }
}

public struct OuraRemote: Sendable {
  public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
  /// The access token; `refresh: true` gets a fresh one (after a 401).
  public typealias Token = @Sendable (_ refresh: Bool) async throws -> String

  let baseURL: URL
  let token: Token
  let transport: Transport

  public init(
    baseURL: URL, token: @escaping Token,
    transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }
  ) {
    self.baseURL = baseURL
    self.token = token
    self.transport = transport
  }

  // MARK: - The four calls

  /// Starts the flow: the Oura authorize URL to open in a web authentication
  /// session (callback scheme `OuraCallback.scheme`).
  public func connectURL() async throws -> URL {
    struct Answer: Decodable { let url: String }
    let answer: Answer = try decode(try await call("POST", "connect"))
    guard let url = URL(string: answer.url), url.scheme?.lowercased() == "https" else { throw OuraRemoteError.unreadable }
    return url
  }

  public func status() async throws -> OuraStatus {
    try decode(try await call("GET", "status"))
  }

  public func disconnect() async throws {
    struct Answer: Decodable { let ok: Bool }
    let answer: Answer = try decode(try await call("POST", "disconnect"))
    if !answer.ok { throw OuraRemoteError.unreadable }
  }

  /// A fresh Oura access token for this account (the server refreshes it
  /// first when it expires within 5 minutes).
  public func ouraToken() async throws -> OuraTokenAnswer {
    struct Answer: Decodable { let accessToken: String }
    let (data, status) = try await send("POST", "token", body: Data("{}".utf8), timeout: 30)
    switch status {
    case 200..<300:
      let answer: Answer = try decode(data)
      return .token(answer.accessToken)
    case 404: return .notConnected
    case 409: return .reconnect(Self.message(data) ?? "Oura needs to be reconnected")
    default: throw OuraRemoteError.server(Self.message(data) ?? "Server answered \(status)")
    }
  }

  // MARK: - Plumbing

  private func decode<T: Decodable>(_ data: Data) throws -> T {
    do { return try JSONDecoder().decode(T.self, from: data) } catch { throw OuraRemoteError.unreadable }
  }

  /// One request with the bearer; a 401 is sent once more with a refreshed token.
  func call(_ method: String, _ path: String, body: Data? = nil, timeout: TimeInterval = 30) async throws -> Data {
    let (data, status) = try await send(method, path, body: body, timeout: timeout)
    if (200..<300).contains(status) { return data }
    throw OuraRemoteError.server(Self.message(data) ?? "Server answered \(status)")
  }

  /// The answer and its status, whatever it is (a 401 tried once more with
  /// a refreshed sign-in); no answer at all is `.offline`.
  func send(_ method: String, _ path: String, body: Data?, timeout: TimeInterval) async throws -> (Data, Int) {
    for refresh in [false, true] {
      var request = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: timeout)
      request.httpMethod = method
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Accept")
      if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
      do {
        request.setValue("Bearer \(try await token(refresh))", forHTTPHeaderField: "Authorization")
        let (data, response) = try await transport(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && !refresh { continue }
        return (data, status)
      } catch let error as OuraRemoteError {
        throw error
      } catch is URLError {
        throw OuraRemoteError.offline
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        throw OuraRemoteError.server(error.localizedDescription)
      }
    }
    throw OuraRemoteError.server("Signed out")
  }

  /// `{ "error": "…" }`.
  static func message(_ data: Data) -> String? {
    struct Answer: Decodable { let error: String }
    return (try? JSONDecoder().decode(Answer.self, from: data)).flatMap { $0.error.isEmpty ? nil : $0.error }
  }
}

extension SupabaseRemote {
  /// The Oura calls against the Edge Function `oura`, signed in as this user.
  public func oura() -> OuraRemote {
    let auth = client.auth
    return OuraRemote(baseURL: config.ouraURL) { refresh in
      refresh ? try await auth.refreshSession().accessToken : try await auth.session.accessToken
    }
  }
}
