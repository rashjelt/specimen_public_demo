// Settings → Devices and Apple Health (step 8a, one group since
// 2026-11-19). Oura's sign-in and tokens stay on the server (the Edge
// Function `oura`): the phone asks it for the sign-in address, opens it in a
// browser sheet (ASWebAuthenticationSession) and is sent back to
// specimen://oura, then fetches Oura itself (local-first step 5). Online only.
import AppleHealth
import AuthenticationServices
import HealthCore
import HealthData
import SwiftUI

/// Settings → Devices and Apple Health: Oura (status, Sync now, Disconnect,
/// Connect and Reconnect), then Apple Health, each under its own small
/// heading in one group (the user's choice, 2026-11-19).
struct DevicesSection: View {
  let connection: SettingsHome.OuraConnection?
  let actions: SettingsActions
  @State private var status: OuraStatus?
  @State private var busy = false
  @State private var message: String?
  @State private var confirmDisconnect = false

  var body: some View {
    SettingsCard {
      SettingsSubheading("Oura")
      LabeledContent("Status") {
        Text(connection != nil ? "Connected" : "Not connected")
          .foregroundStyle(connection != nil ? Color.protein : Color.secondary)
      }
      if !actions.signedIn && !actions.demo {
        // Without an account (step 4): the Oura sign-in lives on the app's server.
        Text("Oura needs an account: the app's server keeps the Oura sign-in.")
          .font(.sm)
          .foregroundStyle(.secondary)
        NavigationLink("Sign in to connect Oura") { SignInForm() }
          .accessibilityIdentifier("settings.oura.signIn")
      } else if status?.configured == false {
        // A server setting, not for people using the app.
        #if DEBUG
          Text("Set OURA_CLIENT_ID and OURA_CLIENT_SECRET in Supabase first (see docs/oura-setup.md).")
            .font(.sm)
            .foregroundStyle(.secondary)
        #endif
      } else if let c = connection {
        connected(c, demo: actions.demo)
      } else {
        Text("One-time connect. Sleep, readiness, activity and HRV then sync every minute while the app is open.")
          .font(.sm)
          .foregroundStyle(.secondary)
        Button("Connect Oura") { Task { await connect() } }
          .disabled(busy)
          .accessibilityIdentifier("settings.oura.connect")
      }
      if let message {
        Text(message).font(.sm).foregroundStyle(.secondary)
      }
      // The server's archive of every Oura record, once (local-first step 5).
      DownloadRow(progress: actions.ouraArchive(), retry: actions.retryOuraArchive)
      SettingsSubheading("Apple Health")
      if let health = actions.appleHealth { AppleHealthRows(health: health) }
      SettingsSubheading("Watch app")
      WatchAppRows(state: WatchLink.shared.state, demo: actions.demo)
    } note: {
      if actions.appleHealth != nil {
        AppleHealthRows.note
      } else {
        Text("Not used in the demo, so made-up data never reaches Apple Health.")
      }
    }
    .task(id: connection != nil) { if actions.signedIn { status = try? await actions.ouraStatus() } }
    .task { await actions.appleHealth?.refreshStatus() }
    .confirmationDialog("Disconnect Oura? Synced history stays.", isPresented: $confirmDisconnect, titleVisibility: .visible) {
      Button("Disconnect", role: .destructive) { Task { await disconnect() } }
    }
  }

  /// The demo shows its made-up connection without Sync now and Disconnect.
  @ViewBuilder
  private func connected(_ c: SettingsHome.OuraConnection, demo: Bool) -> some View {
    NumberRow("Connected", c.connectedAt.map { Format.dateTime($0) } ?? "—")
    NumberRow("Last sync", c.lastSyncAt.map { Format.dateTime($0) } ?? "—")
    // Phase 14: every Oura record, back to the ring's first day.
    NumberRow("All Oura data saved", Self.historyText(c))
    let missing = status?.missingScopes ?? []
    if !missing.isEmpty {
      Text(
        "Oura didn't allow: \(missing.joined(separator: ", ")). These aren't saved. To add them, turn them on for your app in the Oura developer portal, then tap Reconnect Oura (your current connection stays if it doesn't work)."
      )
      .font(.sm)
    }
    if let error = c.lastError {
      Text("Last error: \(error)").font(.sm).foregroundStyle(.red)
    }
    if !demo { ouraButtons(c, missing: missing) }
  }

  @ViewBuilder
  private func ouraButtons(_ c: SettingsHome.OuraConnection, missing: [String]) -> some View {
    Button(busy ? "Working…" : "Sync now") { Task { await syncNow() } }
      .disabled(busy)
      .accessibilityIdentifier("settings.oura.sync")
    Button("Disconnect", role: .destructive) { confirmDisconnect = true }
      .disabled(busy)
      .accessibilityIdentifier("settings.oura.disconnect")
    if !missing.isEmpty || c.lastError?.contains("reconnect") == true {
      Button("Reconnect Oura") { Task { await connect() } }
        .disabled(busy)
        .accessibilityIdentifier("settings.oura.reconnect")
    }
  }

  static func historyText(_ c: SettingsHome.OuraConnection) -> String {
    if c.historyDoneAt != nil {
      // No-break space: the check mark never wraps alone.
      return "back to \(c.historyFrom.map { Format.dayLabel($0) } ?? "the start")\u{a0}✓"
    }
    if let from = c.historyFrom { return "back to \(Format.dayLabel(from)) so far" }
    return "starting…"
  }

  // MARK: - Actions

  /// One action at a time: "Working…" while it runs, then its message.
  private func run(_ work: () async throws -> String?) async {
    busy = true
    message = nil
    defer { busy = false }
    do {
      message = try await work()
    } catch is CancellationError {
    } catch {
      message = (error as? OuraRemoteError)?.description ?? error.localizedDescription
    }
  }

  private func syncNow() async {
    await run {
      // Nil: Oura was disconnected elsewhere, and the rows now offer Connect.
      guard let days = try await actions.ouraSync() else { return nil }
      return "Synced \(days) days ✓"
    }
  }

  private func disconnect() async {
    await run {
      try await actions.ouraDisconnect()
      status = try? await actions.ouraStatus()
      return "Disconnected"
    }
  }

  private func connect() async {
    await run {
      // Closing the sign-in sheet is not an error: no message.
      guard let result = try await actions.ouraConnect() else { return nil }
      var text: String
      switch result {
      case .connected: text = "Oura connected ✓"
      case .syncFailed(let m), .error(let m): text = m
      }
      message = text
      // Connected (an older server's first sync may have failed): the
      // phone's row, then its first fetch; a row not kept is said (answer 11a).
      if case .error = result {} else {
        do {
          try await actions.ouraConnected()
        } catch {
          text = FailureLine.text("Connected, but the phone couldn't keep it", reason: error.localizedDescription)
          message = text
        }
      }
      status = try? await actions.ouraStatus()
      return text
    }
  }
}

/// Apple Health's rows (Apple Health plan steps 1 and 3): Connect Apple
/// Health asks to write blood pressure and food and to read the Watch's
/// workouts and readings (shown again while Apple's sheet has types it
/// hasn't asked about); then when it last wrote, which Watch and its newest
/// data saved, and why a pass couldn't finish. Apple Health never says
/// whether you allowed it, so no "Connected". The note is shown always, so
/// it's read when connecting.
struct AppleHealthRows: View {
  let health: AppleHealth

  var body: some View {
    if !health.asked || health.needsAsking {
      Button("Connect Apple Health") { Task { await health.connect() } }
        .accessibilityIdentifier("settings.appleHealth.connect")
    }
    if health.asked {
      NumberRow("Last written", health.lastWritten.map { Format.dateTime($0) } ?? "—")
      if let watch = health.watch {
        NumberRow("Watch", WatchImport.name(hardware: watch.hardware))
        NumberRow("Last Watch data", Format.dateTime(watch.at))
      }
    }
    if let problem = health.problem {
      Text(problem).font(.sm).foregroundStyle(.red)
    }
    if let problem = health.watchProblem {
      Text(problem).font(.sm).foregroundStyle(.red)
    }
  }

  static var note: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Blood pressure and food are written to Apple Health.")
      Text("What the Watch is for").fontWeight(.semibold).padding(.top, 4)
      Text("Both worn: only the Watch app's gym workouts go into Specimen; the rest of the Watch's data changes nothing.")
      Text("• Sleep, HRV, readiness and activity come from Oura.")
      Text("• Gym calories are counted from your logged sessions.")
      Text("• Watch workouts, VO2 max, breathing rate and wrist temperature are saved for later, but nothing counts them yet.")
    }
  }
}

/// The Watch app's rows (2026-11-28): whether it's installed, and when the
/// phone last sent it templates and exercises. "Installed", never
/// "Connected": the phone can't tell that the Watch has them.
struct WatchAppRows: View {
  let state: WatchLinkState
  let demo: Bool

  var body: some View {
    let status = state.status(demo: demo)
    LabeledContent("Status") {
      Text(status?.text ?? "—")
        .foregroundStyle(status == .installed ? Color.protein : Color.secondary)
    }
    if !demo {
      NumberRow("Last sent", state.lastSent.map { Format.dateTime($0) } ?? "—")
    }
  }
}

/// Opens a web page in the system's sign-in sheet and waits for it to send
/// the phone back to the app's URL scheme.
@MainActor final class WebAuthenticator: NSObject, ASWebAuthenticationPresentationContextProviding {
  private var current: ASWebAuthenticationSession?

  /// The URL the page sent the phone back to; nil when the person closed the sheet.
  func callback(for url: URL, scheme: String) async throws -> URL? {
    try await withCheckedThrowingContinuation { continuation in
      let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { back, error in
        if let error {
          if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
            continuation.resume(returning: nil)
          } else {
            continuation.resume(throwing: error)
          }
        } else {
          continuation.resume(returning: back)
        }
      }
      session.presentationContextProvider = self
      // The browser's own cookies: staying signed in to Oura saves a login.
      session.prefersEphemeralWebBrowserSession = false
      current = session
      if !session.start() {
        continuation.resume(throwing: OuraRemoteError.server("Couldn't open the sign-in page."))
      }
    }
  }

  nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    MainActor.assumeIsolated {
      UIApplication.shared.connectedScenes
        .compactMap { ($0 as? UIWindowScene)?.keyWindow }
        .first ?? ASPresentationAnchor()
    }
  }
}
