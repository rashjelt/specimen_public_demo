import HealthCore
import HealthData
import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model
  /// Settings → App appearance: System (the default), Light or Dark.
  @AppStorage(AppTheme.key) private var theme = AppTheme.system.rawValue

  var body: some View {
    Group {
      switch model.phase {
      case .firstScreen where model.demoOnly:
        DemoFailedView()
      case .firstScreen, .makingDemo(fromButton: true):
        SignInView()
      case .makingDemo(fromButton: false):
        DemoMakingView()
      case .open(let session):
        MainTabView(session: session)
          .id(ObjectIdentifier(session))
      case .changeFailed:
        ContentUnavailableView {
          Label("The app couldn't update its data.", systemImage: "exclamationmark.triangle")
        } description: {
          Text("Nothing is lost: everything from before the update is kept on the phone. The next update will fix it.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
      case .openFailed(let reason, _):
        // Answer 6a (audit-save-failures plan step 4).
        ContentUnavailableView {
          Label(AppStart.openFailedTitle, systemImage: "exclamationmark.triangle")
        } description: {
          if !reason.isEmpty { Text(reason) }
        } actions: {
          TryAgainButton(id: "openFailed.tryAgain") { model.tryOpenAgain() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
      }
    }
    // The app's own text sizes (Font.xs …) whatever the iPhone's Text Size, and
    // iOS's own controls at their default size (decided 2026-11-10).
    .dynamicTypeSize(.large)
    // The demo from Settings couldn't be made: over the reopened data.
    .alert(
      model.demoFailure ?? "", isPresented: Binding(get: { model.demoFailure != nil }, set: { if !$0 { model.demoFailure = nil } })
    ) {
      Button("OK", role: .cancel) {}
    }
    .onChange(of: theme, initial: true) { _, raw in (AppTheme(rawValue: raw) ?? .system).apply() }
  }
}

/// Today · Train · Food · Substances · Body (Run stays hidden). While a
/// night is on, Substances is Night Out, offline too: the 3-hour rule runs on the phone's clock.
struct MainTabView: View {
  let session: UserSession
  @State private var accent: String?
  @State private var tab = Self.firstTab
  @State private var substances: SubstancesHome?
  /// A food day for Food to open (Today's "Log yesterday's food instead").
  @State private var foodDay: String?
  @State private var now = Date()
  /// What the photo-day reminder was last set from.
  @State private var reminder: PhotoReminderInputs?
  @AppStorage(PhotoReminder.key) private var reminderOn = false
  @Environment(\.scenePhase) private var scenePhase
  private let tap = NotificationTap.shared
  private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
  private let ouraTick = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

  /// Today, except in debug launches with SPECIMEN_TAB (read-only Simulator
  /// checks open a tab without tapping, e.g. SIMCTL_CHILD_SPECIMEN_TAB=substances;
  /// insights and settings open on Today).
  static var firstTab: String {
    #if DEBUG
      if let t = ProcessInfo.processInfo.environment["SPECIMEN_TAB"] {
        return t == "insights" || t == "settings" ? "today" : t
      }
    #endif
    return "today"
  }

  var body: some View {
    let nightOn = substances?.isOn(now: now) ?? false
    TabView(selection: $tab) {
      Tab("Today", systemImage: "house", value: "today") {
        TodayView(session: session) { to, day in
          foodDay = day
          tab = to
        }
      }
      Tab("Gym", systemImage: "dumbbell", value: "train") { TrainView(session: session) }
      Tab("Food", systemImage: "fork.knife", value: "food") { FoodView(session: session, openDay: $foodDay) }
      Tab(nightOn ? "Night Out" : "Substances", systemImage: nightOn ? "moon.stars" : "pills", value: "substances") {
        SubstancesView(session: session, home: substances)
      }
      Tab("Body", systemImage: "figure", value: "body") { BodyView(session: session) }
    }
    // Inside the accent, so the sheet it opens gets it too.
    .dayMarks(session)
    .tint(Theme.accent(accent))
    .environment(\.accent, Theme.accent(accent))
    .environment(\.onAccent, Theme.onAccent(accent))
    .onReceive(tick) { now = $0 }
    // On screen: Oura's new days on open, back in the app and every minute.
    .onReceive(ouraTick) { _ in
      if scenePhase == .active { Task { await session.fetchOura() } }
    }
    .task { await session.sync() }
    // These three only steer the shell (the tab's name, the accent, the
    // reminder): a stop leaves the last value and is logged (answer 10a).
    .task {
      do {
        for try await value in session.readouts.substancesHome() { substances = value }
      } catch { ReadoutLog.stopped("substancesHome", error) }
    }
    .task {
      do {
        for try await value in session.readouts.accent() { accent = value }
      } catch { ReadoutLog.stopped("accent", error) }
    }
    // The photo-day reminder follows the photos and settings, the day
    // (back in the app) and its switch. None in the demo: the real copy's
    // reminders stay as they are.
    .task {
      guard !session.isDemo else { return }
      do {
        for try await value in session.readouts.photoReminder() {
          reminder = value
          await PhotoReminder.schedule(value)
        }
      } catch { ReadoutLog.stopped("photoReminder", error) }
    }
    .onChange(of: reminderOn) { if !session.isDemo { Task { await PhotoReminder.schedule(reminder) } } }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { backUpOnLeaving() }
      guard phase == .active else { return }
      now = Date()
      if reminder != nil { Task { await PhotoReminder.schedule(reminder) } }
      // The backups' own work doesn't hold up the sync.
      Task { await session.backups?.opened() }
      Task { await session.sync() }
    }
    .onChange(of: tap.openCamera, initial: true) { _, open in
      guard open else { return }
      tap.openCamera = false
      session.cameraOpen = true
    }
    .fullScreenCover(isPresented: Bindable(session).cameraOpen) { PhotoCameraView(session: session) }
    .signInQuestion(session)
  }

  /// Leaving the app: the cloud backup if a write came since the last one
  /// (Backups.now paces it). iOS gives the copy and the sealing time to
  /// finish; the upload itself runs in the background session.
  private func backUpOnLeaving() {
    guard let backups = session.backups else { return }
    var task = UIBackgroundTaskIdentifier.invalid
    task = UIApplication.shared.beginBackgroundTask(withName: "Backup") { UIApplication.shared.endBackgroundTask(task) }
    Task {
      await backups.now(.leaving)
      UIApplication.shared.endBackgroundTask(task)
    }
  }
}
