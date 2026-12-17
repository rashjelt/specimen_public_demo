// Insights (12a, 2026-11-24): Last week review, then the analyses under
// plain headings, each closed by default: Food (Maintenance calories,
// Protein per meal, Micronutrient intake vs NNR 2023), Gym (Training
// volume, Deload check), Sleep (Sleep regularity, Eating before bed
// and Substances and sleep, which stream in after the rest); then How the
// app works (What this app fixes, AppFixesView.swift; the rest in
// HowTheAppWorksViews.swift). A subject taller than a page opened gets its
// own screen instead (`InsightLink`; own screens step 1, 2026-11-25: only
// Substances and sleep), since a List's opening runs at its own length.
import HealthCore
import HealthData
import SwiftUI

/// A subject Insights opens on, scrolled to (Gym's deload card, 2026-11-24).
enum InsightsOpening { case deload }

/// A sheet, as Settings (the user's ask, 2026-12-08: pushed from the side,
/// it didn't match), held by the tab it opens from, on its `TabScreen`
/// (outside the List, whose rows come and go): Today's pill and Last week
/// review, Gym's deload card (on its Deload check).
struct InsightsView: View {
  let session: UserSession
  var opening: InsightsOpening?
  @State private var periodDays = InsightsPeriod.nutrients.stored  // not @AppStorage: see InsightsPeriod
  @State private var nightsDays = InsightsPeriod.nights.stored
  /// Eating before bed's How it's worked out sheet: kept here, above its List row.
  @State private var mealWorkedOpen = false
  @State private var nutrients: (period: Int, value: InsightsNutrients)?
  @State private var nutrientsUnreadable = false
  @State private var scrolled = false
  @State private var showSources = false
  /// The analyses, read outside the List. Every row is drawn before they
  /// come, so the first frame is the final layout: the list used to start
  /// with only How the app works, which the analyses then pushed down (the
  /// user's find, 2026-12-08: "first show wrong view for little time").
  @State private var home: InsightsHome?
  @State private var homeUnreadable = false
  @Environment(\.dismiss) private var dismiss

  /// Its own stack, as Settings: a row that opens a screen pushes it inside
  /// the sheet; Done closes the sheet from the list (a pushed screen has Back).
  var body: some View {
    NavigationStack {
      content
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
  }

  private var content: some View {
    ScrollViewReader { proxy in
      list(proxy)
        // Once the analyses are there, the Deload check to the top, once.
        .task(id: home == nil) {
          guard deloadOpening, home != nil, !scrolled else { return }
          scrolled = true
          // A frame for the opened rows to be laid out (a List scrolled at once can stop short).
          try? await Task.sleep(for: .milliseconds(100))
          withAnimation(Motion.change) { proxy.scrollTo(Self.deloadId, anchor: .top) }
        }
    }
    .observedFeed(session.readouts.insightsHome, into: $home, failed: $homeUnreadable, restart: 0)
    .modifier(
      NutrientIntakeReader(session: session, periodDays: $periodDays, loaded: $nutrients, unreadable: $nutrientsUnreadable))
    .modifier(KeptPeriods(nutrients: periodDays, nights: nightsDays))
    .inlineTitle("Insights")
    .navigationDestination(isPresented: $showSources) { SourcesView() }
  }

  private var deloadOpening: Bool { opening == .deload }

  private func list(_ proxy: ScrollViewProxy) -> some View {
    CardList {
      UndoneSavesCard(session: session)
      // A row's value on the right comes with the analyses; a row opened
      // before them shows Working it out… (`analysis`).
      InsightSubject(
        title: "Last week review", value: home.map { "\(Format.dayMonth($0.review.from))–\(Format.dayMonth($0.review.to))" }
      ) {
        analysis { WeeklyReviewCard(r: $0.review, frequency: session.gymFrequency, bare: true) }
      }
      // The data first, in groups under plain headings (12a, 2026-11-24).
      InsightHeading("Food") {
        InsightRows(title: "Maintenance calories", value: home.flatMap(MaintenanceSubjectView.value)) {
          analysis { MaintenanceSubjectView(ins: $0) }
        }
        InsightRows(title: "Protein per meal", value: nil) {
          analysis { ProteinSubjectView(protein: $0.protein) }
        }
        InsightRows(title: "Micronutrient intake", value: nil) {
          NutrientGapsView(loaded: $nutrients, periodDays: $periodDays, unreadable: $nutrientsUnreadable)
        }
      }
      InsightHeading("Gym") {
        InsightRows(title: "Training volume", value: nil) {
          analysis { TrainingVolumeView(volume: $0.volume, off: session.hardSetsOff) }
        }
        InsightRows(
          title: "Deload check",
          value: home.map { $0.deload.level == .none ? "Not needed" : DeloadCard.headline($0.deload.level) },
          startOpen: deloadOpening
        ) {
          analysis { DeloadCard(deload: $0.deload, hrvSource: $0.hrvSource, ouraConnected: $0.ouraConnected, detailed: true) }
        }
      }
      InsightHeading("Sleep") {
        InsightRows(title: "Sleep regularity", value: nil) {
          analysis { SleepRegularityView(regularity: $0.regularity, ouraConnected: $0.ouraConnected) }
        }
        InsightRows(title: "Eating before bed", value: nil) {
          // The same nights as Substances and sleep: read when opened.
          LaterValue(values: session.readouts.doseData) { d in
            MealSleepSubjectView(dose: d, periodDays: $nightsDays, workedOpen: $mealWorkedOpen).pinnedToRowTop()
          }
        }
        // Over a page opened (1 457 pt against 742, 2026-11-25): its own screen.
        InsightLink(title: "Substances and sleep", value: nil) {
          SubstancesSleepScreen(session: session, periodDays: $nightsDays)
        }
      }
      HowTheAppWorksSection(demo: session.isDemo, showSources: $showSources)
    }
  }

  /// An opened subject's content once the analyses are read; until then
  /// Working it out…, or the grey line when the read stopped.
  @ViewBuilder private func analysis<C: View>(@ViewBuilder _ content: (InsightsHome) -> C) -> some View {
    if let home {
      content(home)
    } else if homeUnreadable {
      UnreadableLine()
    } else {
      WorkingItOut()
    }
  }

  static let deloadId = "Deload check"
}

/// Insights → Substances and sleep, a screen of its own (own screens step 1,
/// 2026-11-25). Insights doesn't read the year of nights until it's asked
/// for, so there is no copy to start with: "Working it out…" until it arrives.
struct SubstancesSleepScreen: View {
  let session: UserSession
  @Binding var periodDays: Int
  @State private var workedOpen = false

  var body: some View {
    CardList {
      Section {
        LaterValue(values: session.readouts.doseData) { d in
          // How it's worked out is inside the card (its fits' details), its state kept here.
          SubstancesSleepCard(dose: d, periodDays: $periodDays, workedOpen: $workedOpen)
            .task(id: d.halfLife) { keepHalfLife(d.halfLife) }
            .pinnedToRowTop()
        }
      }
    }
    .inlineTitle("Substances and sleep")
    .infoBarButton(open: $workedOpen)
  }

  /// A newly fitted caffeine half-life is kept on the profile when it's seen,
  /// so Substances, the night summary and
  /// export use it when Settings says "From your nights".
  private func keepHalfLife(_ fit: HalfLifeFit) {
    #if DEBUG
      if ProcessInfo.processInfo.environment["SPECIMEN_NO_VIEW_SAVES"] != nil { return }
    #endif
    guard case .fitted(let h, _, _, _) = fit else { return }
    session.keep { try $0.keepCaffeineHalfLife(h) }
  }
}

/// A subject over a page opened (the one-screen ceiling): a row that pushes
/// its own screen, title medium, its answer `.sm` secondary, iOS's chevron
/// (DESIGN.md "A row that opens a new screen").
struct InsightLink<Destination: View>: View {
  let title: String
  let value: String?
  /// A card of its own under the card it belongs to (Today's View night
  /// summary): the title as a `.card` button's, 14 pt semibold in the accent.
  var ownCard = false
  @ViewBuilder let destination: () -> Destination
  @Environment(\.accent) private var accent

  var body: some View {
    NavigationLink(destination: destination) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        if ownCard {
          Text(title).font(.sm.weight(.semibold)).foregroundStyle(accent)
        } else {
          Text(title).fontWeight(.medium)
        }
        Spacer(minLength: 4)
        if let value {
          Text(value).font(.sm).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
      }
      .frame(minHeight: ownCard ? 20 : nil)
    }
  }
}

/// A value that takes a moment: "Working it out…" until it arrives.
struct LaterValue<Value: Sendable, Content: View>: View {
  let values: () -> Readouts.Values<Value>
  @ViewBuilder let content: (Value) -> Content
  @State private var value: Value?
  @State private var unreadable = false

  var body: some View {
    Group {
      if let value {
        content(value)
      } else if unreadable {
        UnreadableLine()
      } else {
        WorkingItOut()
      }
    }
    .task {
      if await ReadoutFeed.run(values(), hadValue: value != nil, receive: { value = $0 }) { unreadable = true }
    }
  }
}

/// What an Insights subject shows while it's worked out: a spinner and
/// the words (one pattern for every subject read when opened, 2026-11-11).
struct WorkingItOut: View {
  var body: some View {
    HStack(spacing: 8) {
      ProgressView().controlSize(.small)
      Text("Working it out…").font(.sm).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

/// A closed-by-default subject: title on the left,
/// a one-line answer on the right, the content below once opened.
struct InsightSubject<Content: View>: View {
  let title: String
  let value: String?
  var startOpen = false
  @ViewBuilder let content: () -> Content

  var body: some View {
    Section {
      InsightRows(title: title, value: value, startOpen: startOpen, content: content)
    }
  }
}

/// Subjects under a plain heading, in one card (Insights' Food, Gym, Sleep
/// and How the app works, 12a): `Section`'s `CardHeader`, as Micronutrients'
/// classes.
struct InsightHeading<Content: View>: View {
  let title: String
  @ViewBuilder let content: () -> Content

  init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
    self.title = title
    self.content = content
  }

  var body: some View {
    Section {
      content()
    } header: {
      CardHeader { Text(title) }
    }
  }
}

/// Subjects under one closable title in one card (Sources' areas): the
/// title, then each subject's own title and content.
struct InsightGroup<Content: View>: View {
  let title: String
  var startOpen = false
  @ViewBuilder let content: () -> Content
  @State private var open: Bool?

  var body: some View {
    let isOpen = open ?? startOpen
    Section {
      InsightTitle(title: title, value: nil, isOpen: isOpen) {
        withAnimation(Motion.openClose(opening: !isOpen)) { open = !isOpen }
      }
      if isOpen { content() }
    }
  }
}

/// A subject's rows: its title and, once opened, its content (inside an
/// `InsightSubject`'s card or an `InsightGroup`'s).
struct InsightRows<Content: View>: View {
  let title: String
  let value: String?
  var startOpen = false
  @ViewBuilder let content: () -> Content
  @State private var open: Bool?

  var body: some View {
    let isOpen = open ?? startOpen
    InsightTitle(title: title, value: value, isOpen: isOpen) {
      withAnimation(Motion.openClose(opening: !isOpen)) { open = !isOpen }
    }
    // The title is unique on Insights, so it can be scrolled to.
    .id(title)
    #if DEBUG
      .onAppear {
        if let q = ProcessInfo.processInfo.environment["SPECIMEN_INSIGHT_OPEN"],
          q == "all" || title.localizedCaseInsensitiveContains(q)
        {
          open = true
        }
      }
    #endif
    if isOpen {
      content()
    }
  }
}

/// The open/close row: title (medium, as Food's openers, 10a), the
/// one-line answer, the chevron.
struct InsightTitle: View {
  let title: String
  let value: String?
  let isOpen: Bool
  let toggle: () -> Void

  var body: some View {
    Button(action: toggle) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(title).fontWeight(.medium).foregroundStyle(.primary)
        Spacer(minLength: 4)
        if let value {
          Text(value)
            .font(.xs)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
        }
        Chevron(open: isOpen)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOpen ? .isSelected : [])
  }
}

// Maintenance calories: InsightsMaintenanceView.swift.

