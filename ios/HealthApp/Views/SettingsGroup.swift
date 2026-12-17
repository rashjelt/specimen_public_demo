// A Settings group (own screens step 2, 2026-11-25): a row with iOS's
// chevron that pushes the group's own screen, as in iOS's own Settings.
// Until then each group opened in place, but a List runs a row's opening at
// its own length (`docs/own-screens-plan.md`), so Substances, taller than a
// page, threw the groups below fast. The rows push a value (`SettingsRoute`),
// not a view, so SettingsView can empty its path in the background: a pushed
// view isn't on the path, and emptying it left the screen up (tried).
import HealthData
import SwiftUI

/// Settings' twelve groups; the raw value is the row's and the screen's title.
enum SettingsGroupKind: String, Hashable {
  case profile = "Profile"
  case today = "Today"
  case gym = "Gym"
  case food = "Food"
  case substances = "Substances"
  case body = "Body"
  case photos = "Progress photos"
  case devices = "Devices and Apple Health"
  case appearance = "App appearance"
  case backups = "Backups"
  case developer = "Developer"
  case account = "Account"
}

/// What a row pushes: the group, and the list's copy of the settings readout
/// for a group that reads it, so its screen is drawn at once (`ios/CLAUDE.md`).
struct SettingsRoute: Hashable {
  let group: SettingsGroupKind
  let first: SettingsHome?

  static func == (a: Self, b: Self) -> Bool { a.group == b.group }
  func hash(into hasher: inout Hasher) { hasher.combine(group) }
}

/// The row in Settings' list, in its heading's card (`SettingsForm`): title
/// medium, iOS's chevron (DESIGN.md "A row that opens a new screen").
struct SettingsGroup: View {
  let group: SettingsGroupKind
  var first: SettingsHome?

  init(_ group: SettingsGroupKind, first: SettingsHome? = nil) {
    self.group = group
    self.first = first
  }

  var body: some View {
    NavigationLink(value: SettingsRoute(group: group, first: first)) {
      Text(group.rawValue).fontWeight(.medium)
    }
    .accessibilityIdentifier("settings.group.\(group.rawValue)")
  }
}

/// A group's own screen: its card in a `CardList`, reading the settings
/// readout itself when the row handed it a copy.
struct SettingsGroupScreen: View {
  let route: SettingsRoute
  let session: UserSession
  let actions: SettingsActions
  /// Closes the Settings sheet (Developer's Try out a demo).
  let close: () -> Void
  @State private var home: SettingsHome?

  init(route: SettingsRoute, session: UserSession, actions: SettingsActions, close: @escaping () -> Void) {
    self.route = route
    self.session = session
    self.actions = actions
    self.close = close
    _home = State(initialValue: route.first)
  }

  var body: some View {
    CardList { card }
      .inlineTitle(route.group.rawValue)
      // Profile's height, Substances' own half-life and the poses are typed in.
      .scrollDismissesKeyboard(.interactively)
      .task {
        guard route.first != nil else { return }
        // A stop keeps Settings' copy on screen and only logs (answer 1a).
        _ = await ReadoutFeed.run(actions.settings(), name: "settingsGroup", hadValue: true) { home = $0 }
      }
  }

  @ViewBuilder private var card: some View {
    switch route.group {
    case .backups:
      if let backups = session.backups { BackupSection(session: session, backups: backups) }
    case .developer: DeveloperSection(close: close)
    case .account: AccountCard(session: session)
    default:
      if let home { areaCard(home) }
    }
  }

  @ViewBuilder private func areaCard(_ h: SettingsHome) -> some View {
    switch route.group {
    case .profile: ProfileSection(profile: h.profile, actions: actions)
    case .today:
      WeeklyReviewSwitch(on: actions.weeklyReview)
      if !h.substances.dailyList { TodayListsSection(lists: h.todayLists, actions: actions) }
    case .gym: GymCard(profile: h.profile, actions: actions)
    case .food: FoodCard(profile: h.profile, actions: actions)
    case .substances: SubstanceSections(settings: h.substances, actions: actions)
    case .body: BodyCard(profile: h.profile, actions: actions)
    case .photos: PhotoSettingsSection(settings: h.photos, actions: actions, demo: actions.demo)
    case .devices: DevicesSection(connection: h.oura, actions: actions)
    case .appearance: AppearanceSection(saved: h.profile.accentColor, actions: actions)
    case .backups, .developer, .account: EmptyView()
    }
  }
}

/// A group's rows in one card with its grey note under it, on the group's screen.
struct SettingsCard<Content: View, Note: View>: View {
  @ViewBuilder let content: Content
  @ViewBuilder let note: Note

  init(@ViewBuilder content: () -> Content, @ViewBuilder note: () -> Note) {
    self.content = content()
    self.note = note()
  }

  var body: some View {
    Section {
      content
    } footer: {
      CardFooter { note }
    }
  }
}

extension SettingsCard where Note == EmptyView {
  init(@ViewBuilder content: () -> Content) {
    self.init(content: content, note: { EmptyView() })
  }
}

/// A grey title over a few rows inside a Settings group (Substances'
/// Caffeine, Nicotine, Alcohol, Supplements; Today's Supplement reminders).
struct SettingsSubheading: View {
  let title: String
  init(_ title: String) { self.title = title }

  var body: some View {
    Text(title)
      .font(.sm.weight(.semibold))
      .foregroundStyle(.secondary)
      .accessibilityAddTraits(.isHeader)
      .rowPadding(top: 12, bottom: 0)
      .listRowSeparator(.hidden)
  }
}
