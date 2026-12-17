// The one Supabase client: sign-in (email + password) and
// reads through PostgREST. RLS limits every read to the signed-in user.
import Foundation
import HealthCore
import Supabase

public struct RemoteConfig: Sendable {
  public let url: URL
  public let anonKey: String

  public init(url: URL, anonKey: String) {
    self.url = url
    self.anonKey = anonKey
  }

  /// The Edge Function `oura` (the Oura calls), on the same Supabase project.
  public var ouraURL: URL { url.appendingPathComponent("functions/v1/oura") }
}

public struct SignedInUser: Sendable, Equatable {
  public let id: String
  public let email: String?
}

public final class SupabaseRemote: Sendable {
  let client: SupabaseClient
  let config: RemoteConfig

  public init(_ config: RemoteConfig) {
    self.config = config
    client = SupabaseClient(
      supabaseURL: config.url,
      supabaseKey: config.anonKey,
      options: .init(auth: .init(emitLocalSessionAsInitialSession: true))
    )
  }

  // MARK: - Auth

  /// The user of the session saved in the Keychain, even if its access
  /// token has expired: the local data opens offline; the token is
  /// refreshed on the next request.
  public var savedUser: SignedInUser? {
    client.auth.currentSession.map { SignedInUser(id: $0.user.id.uuidString.lowercased(), email: $0.user.email) }
  }

  public func signIn(email: String, password: String) async throws -> SignedInUser {
    let session = try await client.auth.signIn(email: email, password: password)
    return SignedInUser(id: session.user.id.uuidString.lowercased(), email: session.user.email)
  }

  /// Forgets the session on the phone even when the server can't be reached.
  public func signOut() async {
    try? await client.auth.signOut(scope: .local)
  }

  // MARK: - Reads

  /// One page of a table in primary-key order, as the raw JSON body, with
  /// the table's exact row count when asked for.
  func page(_ table: MirrorTable, from: Int, to: Int, count: Bool) async throws -> (data: Data, total: Int?) {
    let filter = client.from(table.name).select("*", count: count ? .exact : nil)
    var query: PostgrestTransformBuilder = filter.order(table.primaryKey[0], ascending: true)
    for column in table.primaryKey.dropFirst() {
      query = query.order(column, ascending: true)
    }
    let response = try await query.range(from: from, to: to).execute()
    return (response.data, response.count)
  }
}

// MARK: - Cloud backup (local-first plan step 2)

extension SupabaseRemote {
  static let backupsBucket = "backups"

  /// The account's cloud file `<user id>/backup` and its hidden copy
  /// `<user id>/before-update` in the private `backups` bucket (own folder
  /// only). `online`: the phone has a connection (a background upload would
  /// wait for one instead of failing).
  public func cloudTransport(userId: String, online: @escaping @Sendable () -> Bool) -> CloudTransport {
    let storage = client.storage.from(Self.backupsBucket)
    let file = "\(userId)/backup"
    let copy = "\(userId)/before-update"
    // `validFor`: how long the token must still last when handed over (the
    // SDK only renews one with under 30 s left).
    let request: @Sendable (_ validFor: TimeInterval) async throws -> URLRequest = { [self] validFor in
      guard online() else { throw URLError(.notConnectedToInternet) }
      var session = try await client.auth.session
      if Date(timeIntervalSince1970: session.expiresAt).timeIntervalSinceNow < validFor {
        session = try await client.auth.refreshSession()
      }
      let token = session.accessToken
      var request = URLRequest(url: config.url.appendingPathComponent("storage/v1/object/\(Self.backupsBucket)/\(file)"))
      request.httpMethod = "POST"
      request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
      request.setValue(config.anonKey, forHTTPHeaderField: "apikey")
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
      // Over the one file (the update policy).
      request.setValue("true", forHTTPHeaderField: "x-upsert")
      return request
    }
    return CloudTransport(
      copyBeforeUpdate: {
        do {
          // Storage's copy doesn't overwrite: the old copy goes first.
          guard try await storage.list(path: userId).contains(where: { $0.name == "backup" }) else { return }
          _ = try await storage.remove(paths: [copy])
          try await storage.copy(from: file, to: copy)
        } catch let error as StorageError {
          throw CloudHTTPError(status: Int(error.statusCode ?? "") ?? 500)
        }
      },
      upload: { sealed, upload in
        try await CloudUploads.shared.upload(request(0), file: sealed, upload)
      },
      // The request is made at hand-off: its token must outlast the wait
      // and the upload (an access token lasts an hour, Supabase's default).
      later: { sealed, upload in
        let wait = upload.notBefore?.timeIntervalSinceNow ?? 0
        return try await CloudUploads.shared.later(request(max(0, wait) + 15 * 60), file: sealed, upload)
      },
      latest: {
        do {
          return try await storage.list(path: userId).first(where: { $0.name == "backup" }).map { $0.updatedAt ?? $0.createdAt ?? Date() }
        } catch let error as StorageError {
          throw CloudHTTPError(status: Int(error.statusCode ?? "") ?? 500)
        }
      },
      download: {
        do {
          return try await storage.download(path: file)
        } catch let error as StorageError {
          throw CloudHTTPError(status: Int(error.statusCode ?? "") ?? 500)
        }
      })
  }

  /// Delete all my data, the server's part: the Oura function's
  /// `delete-account` (the account, its tables, its Oura connection and its
  /// files in both buckets), sent until it's done (`DeleteAll.untilDone`).
  /// Throws `DeleteAll.NotSent` when nothing reached the server,
  /// `DeleteAll.SignInAgain` when the sign-in ended with the account still
  /// there, else the last error.
  public func deleteAccount(account: String) async throws {
    try await DeleteAll.serverPart(
      account: account, pending: .keychain,
      token: { try await client.auth.session.accessToken },
      send: { token in
        var request = URLRequest(url: config.ouraURL.appendingPathComponent("delete-account"), timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw CloudHTTPError(status: status) }
      },
      accountGone: { await self.accountGone($0) },
      wait: { attempt in try? await Task.sleep(for: .seconds(2 * attempt)) })
  }

  /// The Oura function's `account-gone` (audit-delete-all step 1): whether
  /// the account of a token, expired or not, is deleted; nil without an
  /// answer (offline, a 5xx, or a token it refuses).
  func accountGone(_ token: String) async -> Bool? {
    var request = URLRequest(url: config.ouraURL.appendingPathComponent("account-gone"), timeoutInterval: 30)
    request.httpMethod = "POST"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse)?.statusCode == 200,
      let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return body["gone"] as? Bool
  }
}

// MARK: - Oura's archive, once (step 5)

extension SupabaseRemote: OuraArchiveSource {
  /// The server's `oura_documents` after a (kind, Oura id), in that order
  /// (a key, so rows the server adds meanwhile never shift a page).
  public func ouraDocuments(after: OuraArchiveCursor?, limit: Int, count: Bool) async throws -> (data: Data, left: Int?) {
    var filter = client.from("oura_documents").select("*", count: count ? .exact : nil)
    if let after {
      let k = Self.quoted(after.kind)
      filter = filter.or("kind.gt.\(k),and(kind.eq.\(k),oura_id.gt.\(Self.quoted(after.ouraId)))")
    }
    let response = try await filter.order("kind").order("oura_id").limit(limit).execute()
    return (response.data, response.count)
  }

  /// A value inside a PostgREST filter, in double quotes.
  static func quoted(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }
}

// MARK: - Photo files (step 8b; the originals' one-time download, step 2)

extension SupabaseRemote {
  /// Short-lived links to read photo files (15 min), by path;
  /// a path the bucket doesn't have is left out.
  func signedURLs(_ paths: [String]) async throws -> [String: URL] {
    var out: [String: URL] = [:]
    for result in try await client.storage.from(Photos.bucket).createSignedURLs(paths: paths, expiresIn: 15 * 60) {
      if case .success(let path, let url) = result { out[path] = url }
    }
    return out
  }
}
