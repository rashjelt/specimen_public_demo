// Settings (step 8a): one sheet from the gear
// on every tab. Under plain headings (2026-11-25): You (Profile); Tabs
// (Today, Gym, Food, Substances, Body, Progress photos); App (the devices,
// App appearance, Backups: BackupViews.swift, not in the demo); Account (the
// account, Developer: not in the demo); then Restore defaults and Sign out
// (AccountSections.swift). Each group is a row that pushes its
// own screen (own screens step 2, 2026-11-25; SettingsGroup.swift, the cards
// in SettingsAreas.swift), and the sheet is back at its list whenever the app
// goes to the background.
// Every switch and picker saves at once to the phone's database (queued for
// the server); only Profile has a Save button. A write the checks refuse
// shows the check's own message. Progress photos since step 8b1
// (PhotoSettingsSection.swift).
import AppleHealth
import HealthCore
import HealthData
import SwiftUI

/// What the Settings screen does to the outside (the database, Oura, sync).
struct SettingsActions {
  /// A change to the phone's database (queued for the server); throws the check's message.
  var write: (_ change: (LocalDatabase) throws -> Void) throws -> Void
  /// The settings readout, which each group's screen reads itself.
  var settings: () -> Readouts.Values<SettingsHome>
  var ouraStatus: () async throws -> OuraStatus
  /// The Oura sign-in in a browser sheet; nil when the person closed it.
  var ouraConnect: () async throws -> OuraCallback?
  var ouraDisconnect: () async throws -> Void
  /// Sync now: the number of days fetched.
  var ouraSync: () async throws -> Int?
  /// Connect came back connected: the phone's row and its first fetch.
  var ouraConnected: () async throws -> Void
  /// The app's open pass (whether Oura is connected, its new days).
  var refresh: () async -> Void
  /// Oura's archive coming from the server, until it's on the phone.
  var ouraArchive: () -> PhotoDownload? = { nil }
  var retryOuraArchive: () -> Void = {}
  /// Writing to Apple Health (the AppleHealth target); nil in the demo.
  var appleHealth: AppleHealth?
  /// The demo: no server, Apple Health or photo reminders.
  var demo = false
  /// Signed in to an account (Oura needs one).
  var signedIn = false
  /// Settings → Gym → Gym frequency, kept on this phone (UserSession.gymFrequency).
  var gymFrequency: Binding<Int> = .constant(Today.gymGoal)
  /// Settings → Gym → Hard sets per muscle, kept the same way (UserSession.hardSetsOff).
  var hardSetsOff: Binding<Set<String>> = .constant(Muscles.hardSetsOffByDefault)
  /// Settings → Today → Last week review, kept the same way (UserSession.weeklyReviewOn).
  var weeklyReview: Binding<Bool> = .constant(true)

  @MainActor
  static func live(_ session: UserSession, _ web: WebAuthenticator) -> SettingsActions {
    SettingsActions(
      write: { try session.write($0) },
      settings: session.readouts.settings,
      ouraStatus: { try await session.oura().status() },
      ouraConnect: {
        let url = try await session.oura().connectURL()
        guard let back = try await web.callback(for: url, scheme: OuraCallback.scheme) else { return nil }
        return OuraCallback.parse(back)
      },
      ouraDisconnect: { try await session.disconnectOura() },
      ouraSync: { try await session.fetchOura(days: OuraFetch.syncNowDays) },
      ouraConnected: { try await session.ouraConnected() },
      refresh: { await session.sync() },
      ouraArchive: { session.ouraArchive },
      retryOuraArchive: { session.downloadOuraArchive() },
      appleHealth: session.appleHealth, demo: session.isDemo, signedIn: session.account != nil,
      gymFrequency: Binding(get: { session.gymFrequency }, set: { session.gymFrequency = $0 }),
      hardSetsOff: Binding(get: { session.hardSetsOff }, set: { session.hardSetsOff = $0 }),
      weeklyReview: Binding(get: { session.weeklyReviewOn }, set: { session.weeklyReviewOn = $0 }))
  }
}

/// The text a failed Settings write shows: the check's message, else "Couldn't save".
func settingsFailure(_ error: Error) -> String {
  (error as? InputError)?.description ?? "Couldn't save"
}

/// The sheet behind the gear: Settings, then Account.
struct SettingsView: View {
  let session: UserSession
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var confirmSignOut = false
  @State private var web = WebAuthenticator()
  /// The pushed group; emptied in the background, so Settings is back at its
  /// list (the groups used to close; the user's 3a, own screens plan).
  @State private var path: [SettingsRoute] = []
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack(path: $path) {
      CardList {
        UndoneSavesCard(session: session)
        Observed(values: session.readouts.settings) { home in
          SettingsForm(
            home: home, backups: session.backups != nil, demo: session.isDemo, signedIn: session.account != nil)
        }
        AccountSections(session: session) { confirmSignOut = true }
      }
      .inlineTitle("Settings")
      .navigationDestination(for: SettingsRoute.self) { route in
        // The sheet's own dismiss: one read on the pushed screen would only go back.
        SettingsGroupScreen(route: route, session: session, actions: .live(session, web)) { dismiss() }
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .confirmationDialog(
        "Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible
      ) {
        Button("Sign out", role: .destructive) {
          dismiss()
          Task { await model.signOut() }
        }
      } message: {
        Text("Everything stays on this phone. Backups stop until you sign in again.")
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { path = [] }
    }
  }
}

/// Settings' rows under plain headings, as Insights' (the user's request,
/// 2026-11-25): You, Tabs, App, Account. A group that reads the settings
/// readout hands its screen the list's copy. Account always has a row: the
/// account or the demo, else Developer.
struct SettingsForm: View {
  let home: SettingsHome
  let backups: Bool
  let demo: Bool
  let signedIn: Bool

  var body: some View {
    InsightHeading("You") {
      SettingsGroup(.profile, first: home)
    }
    InsightHeading("Tabs") {
      // Today, above Gym (the user's order, 2026-11-16): always there since
      // Last week review's switch (2026-12-08); the AM and PM lists' card
      // only without one Daily list.
      SettingsGroup(.today, first: home)
      SettingsGroup(.gym, first: home)
      SettingsGroup(.food, first: home)
      SettingsGroup(.substances, first: home)
      SettingsGroup(.body, first: home)
      SettingsGroup(.photos, first: home)
    }
    InsightHeading("App") {
      SettingsGroup(.devices, first: home)
      SettingsGroup(.appearance, first: home)
      if backups { SettingsGroup(.backups) }
    }
    InsightHeading("Account") {
      if demo || signedIn { SettingsGroup(.account) }
      if !demo { SettingsGroup(.developer) }
    }
  }
}

// MARK: - Rows

/// A switch with a help line that saves when it's flipped (optimistic: put
/// back, with the error, when the write throws).
struct SavedSwitch: View {
  let id: String
  let title: String
  let help: Text
  let value: Bool
  let save: (Bool) throws -> Void
  @State private var on: Bool
  @State private var error: String?

  init(id: String, title: String, help: String, value: Bool, save: @escaping (Bool) throws -> Void) {
    self.init(id: id, title: title, help: Text(help), value: value, save: save)
  }

  /// A help line with its own styling (Food's µ? marker in its colour).
  init(id: String, title: String, help: Text, value: Bool, save: @escaping (Bool) throws -> Void) {
    self.id = id
    self.title = title
    self.help = help
    self.value = value
    self.save = save
    _on = State(initialValue: value)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Toggle(isOn: Binding(get: { on }, set: flip)) {
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
          help.font(.xs).foregroundStyle(.secondary)
        }
      }
      .accessibilityIdentifier(id)
      if let error { Text(error).font(.sm).foregroundStyle(.red) }
    }
    .onChange(of: value) { _, new in on = new }
  }

  private func flip(_ next: Bool) {
    on = next
    error = nil
    do {
      try save(next)
    } catch {
      on = !next
      self.error = settingsFailure(error)
    }
  }
}

/// A line under a section: grey, or red for a failure.
struct Notice: Equatable {
  let text: String
  var failed = false
}

// MARK: - App appearance

/// Light or dark: the iPhone's own setting (the default), or always one.
/// Kept on this phone, like the sparkle.
enum AppTheme: String, CaseIterable {
  case system, light, dark
  static let key = "app.theme"

  var label: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  /// Set on every window, so an open sheet (Settings itself) changes at once
  /// and System really follows the iPhone again: SwiftUI's
  /// `preferredColorScheme` left an open sheet light until it was reopened
  /// (the user's find, 2026-11-16).
  @MainActor
  func apply() {
    let style: UIUserInterfaceStyle =
      switch self {
      case .system: .unspecified
      case .light: .light
      case .dark: .dark
      }
    for scene in UIApplication.shared.connectedScenes {
      for window in (scene as? UIWindowScene)?.windows ?? [] { window.overrideUserInterfaceStyle = style }
    }
  }
}

/// Settings → App appearance: System, Light or Dark; the accent colour from
/// the system colour picker, saved 800 ms after the last change (the picker
/// sends every step); the sparkle.
struct AppearanceSection: View {
  let saved: String?
  let actions: SettingsActions
  @Environment(\.colorScheme) private var scheme
  @AppStorage(AppTheme.key) private var theme = AppTheme.system.rawValue
  @State private var color: String?
  @State private var lastSaved: String?
  @State private var timer: Task<Void, Never>?
  @State private var notice: String?

  /// How long typing pauses before it saves.
  private static let saveAfter: Duration = .milliseconds(800)

  init(saved: String?, actions: SettingsActions) {
    self.saved = saved
    self.actions = actions
    _color = State(initialValue: saved)
    _lastSaved = State(initialValue: saved)
  }

  private var shown: String { color ?? (scheme == .dark ? Accent.defaultDark : Accent.defaultLight) }

  var body: some View {
    SettingsCard {
      // No title of its own: the group's name says it (the user's choice).
      ChoiceRow(
        title: nil, help: nil, id: "settings.theme",
        selection: Binding(get: { AppTheme(rawValue: theme) ?? .system }, set: { theme = $0.rawValue }),
        options: AppTheme.allCases.map { ($0, $0.label) })
      LabeledContent {
        HStack(spacing: 12) {
          Text(color?.uppercased() ?? "Default").font(.xs).monospacedDigit().foregroundStyle(.secondary)
          ColorPicker(
            "Accent color",
            selection: Binding(get: { Theme.accent(shown) }, set: pick),
            supportsOpacity: false
          )
          .labelsHidden()
          .frame(minWidth: 44)
          .accessibilityIdentifier("settings.accent")
        }
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text("Accent color")
          Text("Buttons, checkmarks, rings and charts.").font(.xs).foregroundStyle(.secondary)
        }
      }
      if let color, let warning = Accent.contrastWarning(color) {
        Text(warning).font(.xs).foregroundStyle(.secondary)
      }
      if color != nil {
        Button("Use default") { choose(nil) }
          .accessibilityIdentifier("settings.accent.default")
      }
      if let notice { Text(notice).font(.sm).foregroundStyle(.red) }
      ZingSettingsRows()
    }
    .onChange(of: saved) { _, new in
      color = new
      lastSaved = new
    }
  }

  private func pick(_ picked: Color) {
    guard let hex = Self.hex(picked), hex != shown else { return }
    choose(hex)
  }

  /// Shown at once; saved after the last change, or at once for the default.
  private func choose(_ next: String?) {
    notice = nil
    color = next
    timer?.cancel()
    let actions = actions
    timer = Task {
      if next != nil {
        try? await Task.sleep(for: Self.saveAfter)
      }
      guard !Task.isCancelled else { return }
      save(next, actions)
    }
  }

  private func save(_ next: String?, _ actions: SettingsActions) {
    do {
      try actions.write { try $0.saveAccentColor(next) }
      lastSaved = next
    } catch {
      color = lastSaved
      notice = "Couldn't save — try again."
    }
  }

  /// "#rrggbb" in sRGB, whatever space the picker used.
  static func hex(_ color: Color) -> String? {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    func byte(_ x: CGFloat) -> Int { min(255, max(0, Int(jsRound(Double(x) * 255)))) }
    return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
  }
}
