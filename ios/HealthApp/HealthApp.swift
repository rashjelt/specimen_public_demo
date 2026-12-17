import HealthData
import SwiftUI
import UserNotifications

@main
struct HealthApp: App {
  init() {
    // Before launch ends, so a tap on the photo-day reminder that opened the app is seen.
    UNUserNotificationCenter.current().delegate = NotificationTap.shared
    NumberFields.replaceOnFirstKey()
    // The Blood pressure card's open state, unused since it became its own
    // screen (own screens step 6, 2026-11-26). Can go once the phone has run it.
    UserDefaults.standard.removeObject(forKey: "body.bloodPressureOpen")
    let model = AppModel(config: AppConfig.remote)
    _model = State(initialValue: model)
    // Before launch ends too, so a workout the Watch sent is received.
    WatchLink.shared.start(app: model)
  }

  @State private var model: AppModel

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(model)
    }
    // iOS woke the app for a finished backup upload (CloudUploads).
    .backgroundTask(.urlSession(CloudUploads.identifier)) { await CloudUploads.shared.wake() }
  }
}

/// Supabase URL and anon key from Info.plist, filled at build time from
/// ios/Config/Secrets.xcconfig (gitignored; see Secrets.example.xcconfig).
/// nil without them: the app opens with only the demo.
enum AppConfig {
  static var remote: RemoteConfig? {
    #if DEBUG
      // Simulator checks against local Supabase (npx supabase start):
      // SPECIMEN_SUPABASE_URL=http://127.0.0.1:54321, SPECIMEN_SUPABASE_KEY=<its anon key>.
      let env = ProcessInfo.processInfo.environment
      // The demo-only build (no Secrets.xcconfig) on a Mac that has one.
      if env["SPECIMEN_NO_SERVER"] != nil { return nil }
      if let raw = env["SPECIMEN_SUPABASE_URL"], let url = URL(string: raw), let key = env["SPECIMEN_SUPABASE_KEY"] {
        return RemoteConfig(url: url, anonKey: key)
      }
    #endif
    let info = Bundle.main.infoDictionary ?? [:]
    guard
      let host = info["SupabaseHost"] as? String, !host.isEmpty, !host.hasPrefix("$("),
      let key = info["SupabaseAnonKey"] as? String, !key.isEmpty, !key.hasPrefix("$("),
      let url = URL(string: "https://\(host)")
    else { return nil }
    return RemoteConfig(url: url, anonKey: key)
  }
}
