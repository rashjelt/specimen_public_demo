import HealthCore
import HealthData
import SwiftUI
import os

/// Opens the Settings sheet from inside a tab (Today's profile prompt). Always
/// equal to another, so a new closure doesn't redraw what reads it.
struct OpenSettings: Equatable {
  var action: () -> Void = {}
  func callAsFunction() { action() }
  static func == (_: OpenSettings, _: OpenSettings) -> Bool { true }
}

extension EnvironmentValues {
  @Entry var openSettings = OpenSettings()
}

/// What every tab shares: the title line (the title, and on
/// its right the tab's buttons; the gear only on Today), a failed backup
/// and the saves the step 3 update undid at the top, and the Settings sheet
/// (Account is its last part). No navigation bar on a tab's own screen; a
/// screen it opens has one.
struct TabScreen<Content: View, Trailing: View>: View {
  let title: String
  let session: UserSession
  /// The gear to Settings on the title line (Today only).
  var settings = false
  /// Cards marked `peekHidden` hide while they only peek over the tab bar
  /// (Gym only, 2026-11-29).
  var hidesPeeking = false
  @ViewBuilder let trailing: () -> Trailing
  @ViewBuilder let content: () -> Content

  @State private var showSettings = false
  @Environment(\.accent) private var accent

  var body: some View {
    // Read outside the stack: a reader inside the list's overlay saw a top
    // inset of 0, so the strip under the clock had no height (the design
    // reviewer's find, 2026-11-24).
    GeometryReader { screen in
      stack(clock: screen.safeAreaInsets.top, bar: screen.safeAreaInsets.bottom)
        // The safe area ends at the floating bar's top edge (the bottom
        // EdgeFade is clear there); `PeekHidden` measures against it.
        .environment(\.tabBarTop, screen.frame(in: .global).maxY)
    }
  }

  private func stack(clock: CGFloat, bar: CGFloat) -> some View {
    NavigationStack {
      CardList {
        // The title line is a header, not a row: iOS clips a row to its
        // card's rounded corners even when the card is clear, which cut the
        // corners off Today's title and date (the one title tall enough to
        // reach them).
        Section {
        } header: {
          HStack(alignment: .center, spacing: 8) {
            // Color(.label): a header dims `.primary` to grey.
            Text(title).titleLine().foregroundStyle(Color(uiColor: .label))
            Spacer(minLength: 8)
            trailing()
            if settings {
              Button {
                showSettings = true
              } label: {
                Image(systemName: "gearshape").font(.xl2).foregroundStyle(accent)
                  .frame(width: 44, height: 44)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("Settings")
            }
          }
          // One height on every tab, with or without buttons: the title is
          // centred in the row, so Food's (beside a 44 pt button) sat 4 pt
          // lower than Gym's and Body's (no button), and the first card with it.
          .frame(minHeight: TabScreenMetrics.titleRow)
          .textCase(nil)
          // A header sits 16 pt in from the card's edge; the title
          // sits 4 pt in, as the row had it.
          .padding(.horizontal, -12)
          .padding(.bottom, -TabScreenMetrics.titleGapCut)
        }
        StatusRows(session: session)
        content()
      }
      .peekQuietWatch(on: hidesPeeking)
      .overlay(alignment: .top) { EdgeFade(edge: .top, height: clock) }
      .toolbar(.hidden, for: .navigationBar)
      .environment(\.openSettings, OpenSettings { showSettings = true })
      .sheet(isPresented: $showSettings) { SettingsView(session: session) }
      #if DEBUG
        .onAppear {
          if settings, ProcessInfo.processInfo.environment["SPECIMEN_TAB"] == "settings" { showSettings = true }
        }
      #endif
    }
    // On the stack, not the list, so the screens pushed inside a tab get it
    // too (3a, 2026-11-26).
    .overlay(alignment: .bottom) { EdgeFade(edge: .bottom, height: bar) }
  }

}

/// The background fading in over a tab's edges, over the content, as tall
/// as that edge's safe area. Top: a tab has no navigation bar, so its cards
/// scrolled under the clock and the battery (8a, 2026-11-24); solid behind
/// the clock, clear at the lower edge. Bottom: cards ran under the floating
/// tab bar and their text showed through its glass (2026-11-26); an even
/// fade, clear at the pill's top edge, solid at the screen's edge. With the
/// keyboard up the bottom safe area reaches the keyboard's top, so the fade
/// sits behind the keyboard. Drawing only: it takes no taps and VoiceOver
/// skips it.
struct EdgeFade: View {
  let edge: VerticalEdge
  /// That edge's safe area height.
  let height: CGFloat

  var body: some View {
    VStack(spacing: 0) {
      if edge == .bottom { Spacer(minLength: 0) }
      LinearGradient(
        stops: edge == .top
          ? [
            .init(color: Theme.background, location: 0),
            .init(color: Theme.background, location: TabScreenMetrics.clockSolidPart),
            .init(color: Theme.background.opacity(0), location: 1),
          ]
          : [
            .init(color: Theme.background.opacity(0), location: 0),
            .init(color: Theme.background, location: 1),
          ],
        startPoint: .top, endPoint: .bottom
      )
      .frame(height: height)
      if edge == .top { Spacer(minLength: 0) }
    }
    // From the screen's edge: over the clock, under the tab bar.
    .ignoresSafeArea(edges: edge == .top ? .top : .bottom)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// A tab's top rows, redrawn on their own.
struct StatusRows: View {
  let session: UserSession

  var body: some View {
    UndoneSavesCard(session: session)
    if let backups = session.backups { BackupFailureRow(backups: backups) }
  }
}

enum InlineTitleMetrics {
  /// The top margin under an inline title: with the list's own 10 pt the
  /// first card starts 16 pt below the bar, the gap between cards (it was
  /// about 45 pt; measured with simless).
  static let firstCardGap: CGFloat = 6
}

enum TabScreenMetrics {
  /// The title row's height on every tab: its tallest piece, a 44 pt button.
  static let titleRow: CGFloat = 44
  /// iOS leaves about 37 pt between a header and the next card; the
  /// title keeps 16.
  static let titleGapCut: CGFloat = 15
  /// The strip under the clock is solid down to this share of its height,
  /// then fades out: the clock's digits end at about 70 % of it, and at
  /// 50 % a card still showed behind their lower half (the design
  /// reviewer's find, 2026-11-24).
  static let clockSolidPart: CGFloat = 0.75
}

/// The saves still unsent when the step 3 update came, undone by it: once,
/// in red at the top of every tab where Not saved was, until OK.
struct UndoneSavesCard: View {
  let session: UserSession

  var body: some View {
    if !session.undoneSaves.isEmpty {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(Array(session.undoneSaves.enumerated()), id: \.offset) { _, line in
            Text(line).fontWeight(.semibold)
          }
          Text("These weren't sent before the update and were undone.").font(.sm)
          Button("OK") { session.dismissUndoneSaves() }
            .buttonStyle(.chip)
        }
        .foregroundStyle(.red)
      } header: {
        CardHeader {
          Text("Not saved")
        }
      }
    }
  }
}

/// Watches a readout and shows its sections once the first value arrives.
struct Observed<Value: Sendable, Content: View>: View {
  /// nil: the caller reads the values itself and passes them in `given`.
  var values: (() -> Readouts.Values<Value>)?
  /// The loader row's height: the gap between cards, or 1 pt where it is
  /// the screen's first row (Insights, 2026-11-24: 16 pt there moved the
  /// first card down).
  var gap = ObservedMetrics.gap
  @ViewBuilder let content: (Value) -> Content
  @State private var value: Value?
  /// The readout stopped before its first value (answer 10a).
  @State private var unreadable = false
  private var given: Value?
  private var givenUnreadable = false

  init(values: @escaping () -> Readouts.Values<Value>, gap: CGFloat = ObservedMetrics.gap, @ViewBuilder content: @escaping (Value) -> Content) {
    self.values = values
    self.gap = gap
    self.content = content
  }

  /// Values read outside the List (`observedFeed`): the loader row's task
  /// stops whenever the row is off screen, so a readout that must follow
  /// a change made while scrolled down can't live on it (Gym's hard sets
  /// after a workout from Recent sessions, 2026-11-28).
  init(given: Value?, unreadable: Bool, gap: CGFloat = ObservedMetrics.gap, @ViewBuilder content: @escaping (Value) -> Content) {
    self.given = given
    givenUnreadable = unreadable
    self.gap = gap
    self.content = content
  }

  var body: some View {
    // A clear 1 pt row, always there, that starts the `.task`. Not 0 pt:
    // iOS doesn't count a 0 pt row as appearing, so at times nothing loaded
    // until a scroll (Body showed only Progress photos). Never swapped for
    // the content: a List that replaced a row with sections kept the old
    // row's cell, which left a 16 pt gap (Today, under Protein).
    Section {
      Color.clear
        .frame(height: gap)
        .bareRow()
        .environment(\.defaultMinListRowHeight, 0)
        .accessibilityHidden(true)
        .task {
          guard let values else { return }
          if await ReadoutFeed.run(values(), hadValue: value != nil, receive: { value = $0 }) { unreadable = true }
        }
    }
    .listSectionSpacing(.custom(0))
    if let shown = given ?? value {
      content(shown)
    } else if unreadable || givenUnreadable {
      Section { UnreadableLine() }
    }
  }
}

extension View {
  /// Reads `values` into `into` for as long as this view is on screen, and
  /// again from the start when `restart` changes. On a view outside the
  /// List (the tab's own screen), so scrolling never stops it. `failed`: it
  /// stopped before its first value (answer 10a).
  func observedFeed<Value: Sendable>(
    _ values: @escaping () -> Readouts.Values<Value>, into: Binding<Value?>, failed: Binding<Bool>, restart: Int
  ) -> some View {
    task(id: restart) {
      if await ReadoutFeed.run(values(), hadValue: into.wrappedValue != nil, receive: { into.wrappedValue = $0 }) { failed.wrappedValue = true }
    }
  }
}

/// Reads a readout to its end (audit-save-failures plan step 6, answer 10a).
@MainActor enum ReadoutFeed {
  /// Every value into `receive`; true when it stopped with an error while
  /// nothing had come (`ReadoutFailure.showsLine`: never for a cancel).
  /// Callers only ever set their flag on true: a cancel (scrolled off,
  /// restarted) must not clear a line already shown; a value replaces it.
  /// Every stop but a cancel is logged under `name`, also after a value,
  /// where the screen keeps its content and says nothing (silent-readouts
  /// plan, answers 1a and 2a).
  static func run<Value: Sendable>(
    _ values: Readouts.Values<Value>, name: String = String(describing: Value.self), hadValue: Bool, receive: (Value) -> Void
  ) async -> Bool {
    var had = hadValue
    do {
      for try await v in forced(name) ?? values {
        had = true
        receive(v)
      }
      return false
    } catch {
      ReadoutLog.stopped(name, error)
      return ReadoutFailure.showsLine(hadValue: had, cancelled: error is CancellationError || Task.isCancelled)
    }
  }

  /// Debug only: `SIMCTL_CHILD_SPECIMEN_UNREADABLE=food,night` makes those
  /// readouts throw at once, so a stop's line and log can be seen on the
  /// Simulator (a real read error can't be forced there).
  private static func forced<Value>(_ name: String) -> Readouts.Values<Value>? {
    #if DEBUG
      guard let names = ProcessInfo.processInfo.environment["SPECIMEN_UNREADABLE"],
        names.split(separator: ",").contains(Substring(name))
      else { return nil }
      return AsyncThrowingStream { $0.finish(throwing: CocoaError(.fileReadUnknown)) }
    #else
      return nil
    #endif
  }
}

/// A readout with nothing on screen to say it stopped (RootView's background
/// streams): the system log, never a cancel.
enum ReadoutLog {
  private static let log = Logger(subsystem: "fi.rashjelt.health", category: "readouts")

  static func stopped(_ name: String, _ error: Error) {
    if error is CancellationError || Task.isCancelled { return }
    log.error("\(name, privacy: .public) stopped: \(String(describing: error), privacy: .public)")
  }
}

/// Where a readout's content would stay missing: the grey line of an empty
/// card (DESIGN.md "Empty", Micronutrients' "Nothing … logged yet.").
struct UnreadableLine: View {
  var body: some View {
    Text(ReadoutFailure.text).font(.sm).foregroundStyle(.secondary)
  }
}

enum ObservedMetrics {
  /// The loader row is the gap between cards itself: the list takes the
  /// smaller spacing of two neighbouring sections, so its 0 removes the gap
  /// on both sides.
  static let gap: CGFloat = 16
}

/// "Label ……… value", with an optional unit after the number.
struct NumberRow: View {
  let label: String
  let value: String
  var unit: String?

  init(_ label: String, _ value: String, unit: String? = nil) {
    self.label = label
    self.value = value
    self.unit = unit
  }

  var body: some View {
    LabeledContent(label) {
      Text(value == "—" || unit == nil ? value : "\(value) \(unit!)")
        .monospacedDigit()
    }
  }
}

/// "⋯" on a title line: a tab's tools used now and then (Food's Goal,
/// Library, Export), drawn as the gear is, so the title line stays quiet.
struct MoreMenu<Items: View>: View {
  @ViewBuilder let items: () -> Items
  @Environment(\.accent) private var accent

  var body: some View {
    Menu {
      items()
    } label: {
      Image(systemName: "ellipsis.circle").font(.xl2).foregroundStyle(accent)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .accessibilityLabel("More")
  }
}

extension TabScreen where Trailing == EmptyView {
  init(
    title: String, session: UserSession, settings: Bool = false, hidesPeeking: Bool = false,
    @ViewBuilder content: @escaping () -> Content
  ) {
    self.init(
      title: title, session: session, settings: settings, hidesPeeking: hidesPeeking,
      trailing: { EmptyView() }, content: content)
  }
}
