import Foundation

/// The demo is on, kept across app starts until Leave the demo; in the
/// Simulator SPECIMEN_DEMO=1 starts it. A build with no server settings
/// opens the demo whatever is kept here (`AppStart`).
enum DemoStart {
  /// Held the person's name while the demo had two; any value still means on.
  static let key = "demo.person"

  static var on: Bool {
    get {
      #if DEBUG
        if ProcessInfo.processInfo.environment["SPECIMEN_DEMO"] != nil { return true }
      #endif
      return UserDefaults.standard.string(forKey: key) != nil
    }
    set { UserDefaults.standard.set(newValue ? "on" : nil, forKey: key) }
  }

  /// The moment the demo's year ends: now, except in debug launches with
  /// SPECIMEN_DEMO_TIME=16:04, which make it as at that time today, for
  /// screenshots that match the status bar's clock (2026-11-29).
  nonisolated static func now() -> Date {
    #if DEBUG
      if let t = ProcessInfo.processInfo.environment["SPECIMEN_DEMO_TIME"] {
        let parts = t.split(separator: ":").compactMap { Int($0) }
        if parts.count == 2,
          let at = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
        {
          return at
        }
      }
    #endif
    return Date()
  }
}
