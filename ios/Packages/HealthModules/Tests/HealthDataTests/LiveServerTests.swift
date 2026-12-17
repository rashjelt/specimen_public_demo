import Foundation
import GRDB
import Testing

@testable import HealthData

/// Opt-in checks against the real Supabase project, signed out: every table
/// the phone downloads once (the label history, Oura's archive) must answer,
/// so the names match production, and RLS must give a signed-out client no
/// rows. Run with
///   SUPABASE_HOST=… SUPABASE_ANON_KEY=… swift test --filter LiveServer
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SUPABASE_ANON_KEY"] != nil))
struct LiveServerTests {
  let remote: SupabaseRemote = {
    let env = ProcessInfo.processInfo.environment
    return SupabaseRemote(
      RemoteConfig(url: URL(string: "https://\(env["SUPABASE_HOST"]!)")!, anonKey: env["SUPABASE_ANON_KEY"]!))
  }()

  @Test func downloadsAnswerAndShowNothingSignedOut() async throws {
    let database = try memoryDatabase()
    try await ServerDownloads.history(remote: remote, into: database)
    #expect(await ServerDownloads.ouraArchive(from: remote, into: database) == nil)
    let rows = try await database.writer.read { db in
      try (ServerDownloads.historyTables + ["oura_documents"]).reduce(0) {
        $0 + (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($1.quotedDatabaseIdentifier)") ?? 0)
      }
    }
    #expect(rows == 0)
  }
}
