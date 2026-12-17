// Train (step 3): the readiness note when it fires, the templates (chips,
// the chosen one, Start workout and Start empty workout under it:
// TrainTemplateViews.swift), the deload check when it fires, hard sets per muscle, then Recent sessions and Your exercises, each a row
// opening a screen of its own (TrainTemplateViews.swift). A workout opens
// full screen (SessionView.swift).
import HealthCore
import HealthData
import SwiftUI

struct OpenWorkout: Identifiable {
  let id: String
}

struct TrainView: View {
  let session: UserSession
  @State private var open: OpenWorkout?
  @State private var error: String?
  /// The template tapped in the chips; nil: the last one used.
  @State private var picked: String?
  /// The template whose editor is open.
  @State private var editing: String?
  @State private var naming = false
  @State private var showArchived = false
  /// The chosen template's exercise list.
  @State private var exercisesOpen = false
  /// Workouts closed since Gym opened (here or on Recent sessions): each
  /// restarts its readouts.
  @State private var closedWorkouts = 0
  /// Insights over Gym, opened on its Deload check.
  @State private var showInsights = false
  /// Read on the tab's screen, not in the list (`observedFeed`): Recent
  /// sessions is opened from low down Gym, where the list's loader row is
  /// off screen and its readout stopped.
  @State private var train: TrainHome?
  @State private var trainUnreadable = false

  var body: some View {
    // The cards under Hard sets hide while they only peek over the tab
    // bar (the user's request, 2026-11-29).
    TabScreen(title: "Gym", session: session, hidesPeeking: true) {
      Observed(given: train, unreadable: trainUnreadable) { n in
        if let hrv = n.hrv, Readiness.note(hrv).trendLow {
          Section { ReadinessNote(status: hrv) }
        }
        let chosen = n.chosen(picked)
        TemplateChips(
          templates: n.active, chosenId: chosen?.id,
          pick: { id in
            // The card's height changes with the template (one or two
            // lines of names, an open list closing): the List's own row
            // animation moves the page under it, not a snap (your find,
            // 2026-11-25). Not the pills' glide: on that curve the card
            // jerked.
            withAnimation(Motion.change) {
              if id != chosen?.id { exercisesOpen = false }
              picked = id
            }
          }, new: { naming = true })
        if let chosen {
          TemplateSection(session: session, template: chosen, open: $exercisesOpen, edit: { editing = chosen.id })
        } else {
          NoTemplateSection()
        }
        StartButtons(startTemplate: chosen.map { t in { start(t.id) } }, startEmpty: { start(nil) })
        if let error { Section { Text(error).foregroundStyle(.red) } }
        // Under the Start buttons (your pick, 2026-11-28): starting a
        // workout is what Gym opens for; the deload hint is read after it.
        if n.deload.level != .none {
          // Opens Insights as a sheet on its Deload check, so the row has
          // the sheet opener's chevron, not iOS's push chevron.
          Section {
            Button {
              showInsights = true
            } label: {
              HStack {
                DeloadCard(deload: n.deload, hrvSource: n.hrvSource)
                Spacer(minLength: 4)
                ScreenChevron()
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accentCard()
          }
        }
        // The destinations sit on this card, which is always there: on the
        // pill row they hid its bareRow from the List, which drew the card's
        // white behind the pills.
        MuscleLoadSection(hardSets: Muscles.shown(n.hardSets, off: session.hardSetsOff))
          .navigationDestination(item: $editing) { id in
            TemplateEditorView(
              session: session, templateId: id, first: n.templates.first { $0.id == id }, opened: { picked = $0 })
          }
          .navigationDestination(isPresented: $showArchived) {
            ArchivedTemplatesView(session: session, first: n.archived)
          }
        ArchivedTemplatesRow(count: n.archived.count) { showArchived = true }
        // A card of its own opening its screen: opened in place it was over
        // a page (own screens step 5, RecentSessionsView).
        Section {
          InsightLink(title: "Recent sessions", value: nil) {
            RecentSessionsView(session: session, first: n, closed: { closedWorkouts += 1 })
          }
          .rowPadding(14)
          .peekHidden()
        }
        if !n.onTemplate.isEmpty || !n.others.isEmpty {
          Section {
            NavigationLink {
              YourExercisesView(session: session, first: n)
            } label: {
              Text("Your exercises").fontWeight(.medium)
            }
            .rowPadding(14)
            .peekHidden()
          }
        }
      }
    }
    .observedFeed(session.readouts.train, into: $train, failed: $trainUnreadable, restart: closedWorkouts)
    // On the tab's NavigationStack, so it runs when Train opens, not when a
    // screen pushed from it closes.
    .onAppear { exercisesOpen = false }
    .namePrompt("New template", isPresented: $naming, button: "Create", onSave: create)
    // Closing a workout reads Gym again: under the full screen its readout
    // stopped, and the hard sets kept the workout as it started (0 sets).
    .fullScreenCover(item: $open, onDismiss: { closedWorkouts += 1 }) { w in
      SessionView(session: session, sessionId: w.id, onDelete: deleteWorkout)
    }
    .sheet(isPresented: $showInsights) { InsightsView(session: session, opening: .deload) }
    // Workouts left without a set (the app closed mid-workout, or made
    // before the rule) go once they are a day old.
    .task { session.keep { try $0.deleteEmptySessions(startedBefore: Date().addingTimeInterval(-86_400)) > 0 } }
  }

  /// + New: the template, chosen, its editor open and empty.
  private func create(_ name: String) {
    do {
      let id = try session.write { try $0.createTemplate(name: name) }
      error = nil
      picked = id
      editing = id
    } catch {
      self.error = "Couldn't make the template on this phone: \(error)"
    }
  }

  /// The workout's Delete (2026-11-26): its screen has closed already; the
  /// write runs off the main thread, where it waited behind a sync's.
  private func deleteWorkout(_ id: String) {
    Task {
      do {
        try await session.writeOffMain { try $0.deleteSession(id: id) }
        error = nil
      } catch {
        self.error = "Couldn't delete the workout on this phone: \(error)"
      }
    }
  }

  private func start(_ templateId: String?) {
    do {
      let id = try session.write { try $0.startSession(templateId: templateId) }
      error = nil
      open = OpenWorkout(id: id)
    } catch {
      self.error = "Couldn't start the workout on this phone: \(error)"
    }
  }
}


/// The deload hint (Train: only when it fires; Insights: detailed).
struct DeloadCard: View {
  let deload: DeloadResult
  let hrvSource: Device?
  var ouraConnected = false
  var detailed = false
  @State private var workedOpen = false

  static func headline(_ level: DeloadResult.Level) -> String {
    switch level {
    case .deload: "Time for a deload"
    case .consider: "Consider a deload"
    case .none: "No deload needed now"
    }
  }

  var body: some View {
    let need = Deload.recentWeeks + Deload.baselineWeeks
    let recent = deload.volume.weeks.prefix(Deload.recentWeeks).map { Format.num($0.sets, 0) }
    VStack(alignment: .leading, spacing: 6) {
      if !detailed {
        Text(Self.headline(deload.level))
          .fontWeight(.semibold)
          .foregroundStyle(.tint)
      }
      // Insights only: the ⓘ on the first line, the three signals, the
      // method in its sheet (2026-11-27); Gym's card is the headline and why.
      if let why {
        if detailed {
          InfoLine(open: $workedOpen) { Text(why).font(.sm).foregroundStyle(.secondary) }
        } else {
          Text(why).font(.sm).foregroundStyle(.secondary)
        }
      }
      if detailed {
        VStack(alignment: .leading, spacing: 6) {
          VStack(alignment: .leading, spacing: 1) {
            if why == nil {
              InfoLine(open: $workedOpen) { Text("1. Volume (working sets/week)").foregroundStyle(.secondary) }
            } else {
              Text("1. Volume (working sets/week)").foregroundStyle(.secondary)
            }
            Text(
              (deload.volume.high == nil
                ? "Needs \(need) completed weeks of training (\(deload.volume.weeks.count) so far)."
                : "Last \(Deload.recentWeeks) weeks \(recent.joined(separator: ", ")) vs \(Format.num(deload.volume.baseline ?? 0, 0)) before → \(deload.volume.high == true ? "stayed high" : "came down").")
                + (deload.volume.weeksSinceLighter.map { " \($0) weeks since a lighter week." } ?? "")
            )
          }
          VStack(alignment: .leading, spacing: 1) {
            Text("2. Strength (last \(Deload.strengthDays / 7) weeks)").foregroundStyle(.secondary)
            Text(
              deload.strength.trend == nil
                ? "Needs \(Deload.minLifts)+ lifts with \(Deload.minSessions)+ sessions over \(Deload.minSpanDays / 7)+ weeks."
                : "\(Format.signed(deload.strength.pctPerWeek ?? 0, 1)) %/week across \(deload.strength.lifts) lifts → \(trendText(deload.strength.trend!))."
            )
          }
          VStack(alignment: .leading, spacing: 1) {
            Text("3. HRV").foregroundStyle(.secondary)
            Text(hrvLine)
          }
        }
        .font(.sm)
        .monospacedDigit()
        // A List row cut the volume line at one line ("stayed high. 8…", 2026-11-27).
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 2)
      }
    }
    .workedOutSheet(open: $workedOpen) {
      HowPoints(items: [
        "A deload is about a week of reduced training stress, e.g. fewer sets, or sets stopped further from failure, then build back up.",
        "Strength: the trend of your lifts' estimated one-rep max (e1RM). Below ±\(Format.num(Deload.stallPctPerWeek, 1)) %/week counts as not progressing, so a slow creep or a zig-zag counts too, not only a drop.",
        "Deloads typically come every 4–6 weeks and last about a week, either planned or when fatigue shows (Bell 2023).",
      ])
    }
  }

  private func trendText(_ t: DeloadResult.Trend) -> String {
    switch t {
    case .progressing: "progressing"
    case .stalled: "not progressing"
    case .falling: "falling"
    }
  }

  private var hrvLine: String {
    let raw: String
    if let below = deload.hrvBelow {
      raw = "\(below ? "below" : "within or above") your normal range\(hrvSource.map { " (\($0.label))" } ?? "")"
    } else if ouraConnected {
      raw = "not enough nights yet for your HRV baseline"
    } else {
      raw = "not checked: no HRV (connect Oura)"
    }
    return raw.prefix(1).uppercased() + raw.dropFirst() + "."
  }

  private var why: String? {
    switch deload.level {
    case .deload:
      return "Training volume has stayed high, strength isn't progressing and your HRV is below your normal range."
    case .consider where deload.hrvBelow == nil:
      return "Training volume has stayed high and strength isn't progressing. HRV wasn't checked."
    case .consider:
      return "Strength isn't progressing and it's been \(deload.volume.weeksSinceLighter ?? 0) weeks without a lighter week."
    case .none:
      return nil
    }
  }
}

/// The readiness note, with Train's or Today's advice, shown only when
/// HRV trends low. The line after a marked night ("Low HRV after nicotine
/// is expected…") is gone from both screens (user's call, 2026-11-25): the
/// night summary already says it.
struct ReadinessNote: View {
  enum Context { case train, today }
  let status: HrvStatus
  var context: Context = .train

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(
        status.acuteLow
          ? "Last night's HRV was unusually low for you." : "Your HRV has trended below your normal range this week."
      )
      .fontWeight(.medium)
      .foregroundStyle(.tint)
      Text(
        context == .train
          ? "Consider an easier session today — fewer hard sets or more reps in reserve — and keep sleep and food on track."
          : "If you train hard today, consider going easier. Illness, alcohol, stress or short sleep are common causes."
      )
      .foregroundStyle(.secondary)
    }
    .font(.sm)
    .accentCard()
  }
}

/// Hard sets per muscle (Specimen's own since
/// 2026-11-12): Week (today's food day and the 6 before) or Month (30 food
/// days as a weekly average), on a 0–25 scale shaded from the band's 10 to
/// the end (19, 2026-11-24: over 20 still helps, so the green doesn't stop
/// at `hardSetBand.high`, which the status and Insights still read);
/// under 10 in the accent, else Theme.onTrack.
struct MuscleLoadSection: View {
  let hardSets: [MuscleHardSets]
  @State private var span = Muscles.HardSetSpan.week
  private static let scale = 25.0
  /// The numbers' column, wide enough for "12.5", so they line up.
  private static let numberWidth: CGFloat = 36

  var body: some View {
    // One card: the title and note inside, the muscles 8 pt
    // apart with no lines between them (a row each was twice as tall).
    Section {
      VStack(alignment: .leading, spacing: 0) {
        Text("Hard sets per muscle").fontWeight(.semibold)
        WebSegmented(selection: $span, options: [(.week, "Week"), (.month, "Month")], inCard: true)
          .padding(.top, 8)
        Text(span == .week ? "Last 7 days" : "Weekly average, last 30 days")
          .font(.xs)
          .foregroundStyle(.secondary)
          .padding(.top, 6)
        VStack(spacing: 8) {
          ForEach(hardSets, id: \.group) { row($0.group, span == .week ? $0.week : $0.month) }
        }
        .padding(.top, 12)
      }
      .rowPadding(16)
    }
  }

  /// The names' column, wide enough for "Hamstrings" and "Front delts"
  /// (about 73 pt at 14 pt; Specimen's text sizes are fixed).
  private static let nameWidth: CGFloat = 84

  /// One line per muscle (2026-11-13): the name, the bar, the number right
  /// after it. No "(8 direct)" or "(indirect)": the half-set rule is in the
  /// exercise form and How the app works → Training.
  private func row(_ group: String, _ n: HardSetCount) -> some View {
    HStack(spacing: 8) {
      Text(group)
        .lineLimit(1)
        .frame(width: Self.nameWidth, alignment: .leading)
      bar(n)
      Text(Muscles.setsText(n.sets))
        .fontWeight(.semibold)
        .frame(minWidth: Self.numberWidth, alignment: .trailing)
    }
    .font(.sm)
    .monospacedDigit()
  }

  private func bar(_ n: HardSetCount) -> some View {
    GeometryReader { g in
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.background)
        // Rounded ends, as the track and the fill; the right one is the track's.
        Capsule()
          .fill(Theme.goalBand)
          .frame(width: g.size.width * (Self.scale - Muscles.hardSetBand.low) / Self.scale)
          .offset(x: g.size.width * Muscles.hardSetBand.low / Self.scale)
        Capsule()
          .fill(n.isLow ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.onTrack))
          .frame(width: g.size.width * min(1, n.sets / Self.scale))
      }
      .clipShape(Capsule())
    }
    .frame(height: 8)
  }
}
