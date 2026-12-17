// Step 8b2: the photo-day reminder, a notification on the phone. Set on this phone in Settings → Progress
// photos; the time is the photo settings' reminder time. The next photo days
// (Photos.reminderDays: Tomorrow and Skip move them, a day whose photo is
// taken has none) are set again whenever the photos, the settings or the
// day change, so nothing waits on the server. Tapping it opens the camera.
import Foundation
import HealthCore
import HealthData
import Observation
import UserNotifications

enum PhotoReminder {
  /// On this phone (UserDefaults; off until turned on).
  static let key = "photoReminder"
  nonisolated static let prefix = "photo-day-"

  static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

  /// Asks the first time; false when notifications aren't allowed.
  static func allowed() async -> Bool {
    let center = UNUserNotificationCenter.current()
    switch await center.notificationSettings().authorizationStatus {
    case .authorized, .provisional, .ephemeral: return true
    case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    default: return false
    }
  }

  /// Replaces the photo-day notifications with the next ones (none when off).
  static func schedule(_ inputs: PhotoReminderInputs?, now: Date = Date()) async {
    let center = UNUserNotificationCenter.current()
    let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
    center.removePendingNotificationRequests(withIdentifiers: old)
    guard isOn, let inputs, await center.notificationSettings().authorizationStatus == .authorized else { return }
    let (hour, minute) = inputs.time
    for day in inputs.days(today: FoodDay.dayKey(now)) {
      let parts = day.split(separator: "-").compactMap { Int($0) }
      guard parts.count == 3 else { continue }
      let when = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour, minute: minute)
      guard let date = Calendar.current.date(from: when), date > now else { continue }
      let content = UNMutableNotificationContent()
      content.title = "Progress photo day"
      content.body = "Same place, light and time as last time."
      content.sound = .default
      let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
      try? await center.add(UNNotificationRequest(identifier: prefix + day, content: content, trigger: trigger))
    }
  }
}

/// Notifications while the app is open, and a tap on one: the photo-day
/// reminder opens the camera (MainTabView watches `openCamera`).
@Observable final class NotificationTap: NSObject, UNUserNotificationCenterDelegate {
  static let shared = NotificationTap()
  var openCamera = false

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound, .list])
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.notification.request.identifier.hasPrefix(PhotoReminder.prefix) {
      Task { @MainActor in NotificationTap.shared.openCamera = true }
    }
    completionHandler()
  }
}
