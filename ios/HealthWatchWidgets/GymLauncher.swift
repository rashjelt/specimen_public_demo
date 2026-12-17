// The Watch app's one complication: a launcher with no data. A tap opens the
// Watch app (WidgetKit's default), so there is no timeline to refresh and
// no link to the app's model.
import SwiftUI
import WidgetKit

@main
struct HealthWatchWidgets: WidgetBundle {
  var body: some Widget {
    GymLauncher()
  }
}

struct GymLauncher: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "GymLauncher", provider: LauncherTimeline()) { _ in
      LauncherEntryView()
    }
    .configurationDisplayName(AppName.shown)
    .description("Open the app.")
    .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
  }
}

// The name can change (decisions.md "App name"), so it is read from the Watch
// app that holds this extension (…/HealthWatch.app/PlugIns/x.appex), never
// written here.
enum AppName {
  static let shown: String = {
    let app = Bundle(url: Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent())
    for bundle in [app, Bundle.main].compactMap({ $0 }) {
      for key in ["CFBundleDisplayName", "CFBundleName"] {
        if let name = bundle.object(forInfoDictionaryKey: key) as? String, !name.isEmpty { return name }
      }
    }
    return ""
  }()
}

struct LauncherEntry: TimelineEntry {
  let date: Date
}

// One entry that never expires: the face never wakes the extension again.
struct LauncherTimeline: TimelineProvider {
  func placeholder(in context: Context) -> LauncherEntry { LauncherEntry(date: .now) }

  func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) {
    completion(LauncherEntry(date: .now))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
    completion(Timeline(entries: [LauncherEntry(date: .now)], policy: .never))
  }
}

struct LauncherEntryView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View { LauncherView(family: family) }
}

// No colour of its own: the face tints it (accented), and full colour keeps
// the system's white. The symbol is in the accent group so a tinted face
// colours it. The family comes in as a value so a snapshot outside a face
// can draw each shape.
struct LauncherView: View {
  let family: WidgetFamily

  private let symbol = "dumbbell.fill"
  private let label = "Gym"

  var body: some View {
    switch family {
    case .accessoryCircular:
      Image(systemName: symbol)
        .font(.title2)
        .widgetAccentable()
        .accessibilityLabel(label)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    case .accessoryCorner:
      Image(systemName: symbol)
        .font(.title3)
        .widgetAccentable()
        .accessibilityLabel(label)
        .widgetLabel(label)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    case .accessoryInline:
      Label(label, systemImage: symbol)
        .containerBackground(for: .widget) {}
    default:
      HStack {
        Image(systemName: symbol)
          .font(.title2)
          .widgetAccentable()
        Text(label)
          .font(.headline)
        Spacer(minLength: 0)
      }
      .accessibilityElement(children: .combine)
      .containerBackground(for: .widget) {}
    }
  }
}
