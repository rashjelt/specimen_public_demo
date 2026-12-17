// A day marked not logged (docs/skip-day-plan.md step 3): the small sheet
// (From, To, Food, Substances, one button; answer 6B), the "Not logged" row
// with Undo on Food and Substances, and the question before a log on a
// marked day (answer 5c), all through one modifier, `.dayMarks(session)`, on
// each screen or sheet that logs. The rules are in HealthCore (DayMarks,
// DayMarkPick.swift). Step 4: Today's "Substances too?" after "Not logged".
import HealthCore
import HealthData
import SwiftUI

/// What a view under `.dayMarks(session)` can do with marks. Outside one,
/// a log saves at once and nothing opens.
struct DayMarkContext {
  var rows: [DayMarkRow] = []
  fileprivate var asking: ((String, LogKinds, @escaping () -> Void) -> Void)?
  fileprivate var opening: ((String, Bool) -> Void)?

  func mark(on day: String) -> DayMarkRow? { DayMarks.mark(rows, on: day) }

  /// Runs `save` at once, or after the question when the log lands on a
  /// marked day's flag it counts toward. The log is saved as entered either
  /// way. No day: no log (an untick), never asked.
  func ask(day: String?, _ kinds: LogKinds, save: @escaping () -> Void) {
    if let asking, let day { asking(day, kinds, save) } else { save() }
  }

  /// The sheet, on `day` (that day's switches when it is marked).
  func open(day: String, fromSubstances: Bool = false) { opening?(day, fromSubstances) }
}

extension LogKinds {
  /// A supplement's tick: a product is an intake, a supplement food a food entry.
  static func of(_ s: Supplement) -> LogKinds { s.product != nil ? .intake : .foodEntry(substances: [s.food?.substance]) }
}

extension EnvironmentValues {
  @Entry var dayMarks = DayMarkContext()
}

extension View {
  /// Marks for this screen: the sheet, the rows' data and the question
  /// before a log. On a screen, and again inside each sheet that logs (a
  /// question can't show from under a sheet).
  func dayMarks(_ session: UserSession) -> some View { modifier(DayMarksModifier(session: session)) }
}

/// The flags answered "Keep it not logged", per day: asked once each while
/// the app runs, again after any change to the marks.
@MainActor private enum KeptDays {
  static var kept: [String: LogKinds] = [:]
}

private struct DayMarksModifier: ViewModifier {
  let session: UserSession
  @State private var state = DayMarkState(rows: [], firstLog: nil)
  @State private var question: Question?
  @State private var sheet: SheetOpen?
  @State private var failure: String?

  struct Question {
    let day: String
    /// The marked flags the log lands on.
    let hit: LogKinds
    let save: () -> Void
  }

  struct SheetOpen: Identifiable {
    let day: String
    let fromSubstances: Bool
    var id: String { "\(day):\(fromSubstances)" }
  }

  func body(content: Content) -> some View {
    let rows = state.rows
    content
      .environment(
        \.dayMarks,
        DayMarkContext(
          rows: rows,
          asking: { day, kinds, save in
            if let hit = DayMarks.asks(rows, day: day, kinds: kinds, kept: KeptDays.kept) {
              question = Question(day: day, hit: hit, save: save)
            } else {
              save()
            }
          },
          opening: { day, fromSubstances in sheet = SheetOpen(day: day, fromSubstances: fromSubstances) })
      )
      .task {
        var first = true
        // No place of its own on screen: a stop only logs (answer 2a).
        _ = await ReadoutFeed.run(session.readouts.dayMarkState(), name: "dayMarks", hadValue: false) { value in
          // A changed mark asks again; the rows it adds or removes move
          // on Motion.change (DESIGN.md), the first read draws at once.
          if first {
            state = value
            first = false
          } else {
            if value.rows != state.rows { KeptDays.kept = [:] }
            withAnimation(Motion.change) { state = value }
          }
        }
      }
      .confirmationDialog(
        "This day is marked not logged",
        isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
        titleVisibility: .visible, presenting: question
      ) { q in
        Button("Count the day again") { countAgain(q) }
        Button("Keep it not logged") {
          KeptDays.kept = DayMarks.keeping(KeptDays.kept, day: q.day, q.hit)
          q.save()
        }
        Button("Cancel", role: .cancel) {}
      } message: { q in
        Text("Marked for \(Self.what(q.hit)). What you log is saved either way.")
      }
      .alert(
        "Couldn't save on this phone", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(failure ?? "")
      }
      .sheet(item: $sheet) { s in
        DayMarkSheet(session: session, state: state, day: s.day, fromSubstances: s.fromSubstances)
      }
  }

  static func what(_ k: LogKinds) -> String {
    k.food && k.substances ? "food and substances" : k.food ? "food" : "substances"
  }

  /// The mark comes off first; if that fails nothing is logged, so the
  /// day is never shown counted while it isn't.
  private func countAgain(_ q: Question) {
    do {
      try session.write { try $0.countDayAgain(day: q.day, q.hit) }
      q.save()
    } catch {
      failure = "\(error)"
    }
  }
}

/// The small sheet (DESIGN.md "A small sheet"): From, To, Food, Substances
/// and one button. Opened on a marked day it shows that day's switches; both
/// off there, the button counts the day again.
struct DayMarkSheet: View {
  let session: UserSession
  let state: DayMarkState
  let day: String
  @Environment(\.dismiss) private var dismiss
  @State private var pick: DayMarkPick
  @State private var error: String?
  @State private var contentHeight: CGFloat = 320
  @State private var barHeight: CGFloat = 0

  init(session: UserSession, state: DayMarkState, day: String, fromSubstances: Bool) {
    self.session = session
    self.state = state
    self.day = day
    _pick = State(initialValue: DayMarks.opening(state.rows, day: day, fromSubstances: fromSubstances))
  }

  private var action: DayMarkSave { DayMarks.save(pick, state.rows) }

  private var buttonTitle: String {
    if case .remove = action { return "Count the day again" }
    return DayMarks.single(pick, state.rows) == nil ? "Mark not logged" : "Save"
  }

  var body: some View {
    let today = FoodDay.dayKey(Date())
    let first = DayMarks.firstDay(firstLog: state.firstLog, today: today)
    let last = FoodDay.addDays(today, DayMarks.maxDaysAhead)
    NavigationStack {
      VStack(spacing: 0) {
        Text("Not logged")
          .font(.lg.weight(.semibold))
          .multilineTextAlignment(.center)
        Text("What's logged stays saved; the day just isn't counted.")
          .font(.sm)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          .padding(.top, 4)
        VStack(spacing: 0) {
          dayRow("From", day: pick.from, range: first...last) { pick = DayMarks.moving(pick, from: $0, state.rows) }
          Hairline()
          dayRow("To", day: pick.to, range: max(pick.from, first)...last) { pick = DayMarks.moving(pick, to: $0, state.rows) }
          Hairline()
          Toggle("Food", isOn: $pick.food)
          Hairline()
          Toggle("Substances", isOn: $pick.substances)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .cardBackground()
        .padding(.top, 20)
        if let error {
          Text(error)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .cardBackground()
            .padding(.top, 16)
        }
        Button(buttonTitle, action: save)
          .buttonStyle(.accentFill)
          .padding(.top, 16)
      }
      .font(.base)
      .padding([.horizontal, .bottom], 16)
      .frame(maxWidth: .infinity)
      // A red line goes once the pick changes.
      .onChange(of: pick) { if error != nil { withAnimation(Motion.change) { error = nil } } }
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
      .frame(maxHeight: .infinity, alignment: .top)
      .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { barHeight = $0 }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
      }
      .navigationBarTitleDisplayMode(.inline)
      .containerBackground(Theme.background, for: .navigation)
    }
    .presentationDetents([.height(contentHeight + barHeight)])
  }

  /// A day's row: its label and iOS's compact date picker, on the food day's clock.
  private func dayRow(_ label: String, day: String, range: ClosedRange<String>, set: @escaping (String) -> Void)
    -> some View
  {
    DatePicker(
      label,
      selection: Binding(get: { Self.date(day) }, set: { set(FoodDay.dayKey($0)) }),
      in: Self.date(range.lowerBound)...Self.date(range.upperBound), displayedComponents: .date
    )
    .environment(\.timeZone, FoodDay.timeZone)
  }

  /// Noon on the day, so no clock change moves it to another date.
  private static func date(_ day: String) -> Date { Date(timeIntervalSince1970: FoodDay.zonedToUtcMs(day, 12, 0) / 1000) }

  private func save() {
    do {
      switch action {
      case .remove(let d): try session.write { try $0.clearDayMark(day: d) }
      case .mark(let p):
        try session.write { try $0.setDayMarks(from: p.from, to: p.to, food: p.food, substances: p.substances) }
      }
      dismiss()
    } catch let e as InputError {
      withAnimation(Motion.change) { error = e.description }
    } catch {
      withAnimation(Motion.change) { self.error = "Couldn't save on this phone: \(error)" }
    }
  }
}

/// "Mark a day not logged" in a ⋯ menu, opening the sheet on `day` (the day
/// on screen).
struct DayMarkMenuItem: View {
  let day: String
  var fromSubstances = false
  @Environment(\.dayMarks) private var marks

  var body: some View {
    Button("Mark a day not logged", systemImage: "calendar.badge.minus") {
      marks.open(day: day, fromSubstances: fromSubstances)
    }
  }
}

/// "Not logged" with Undo, on a marked day: under Food's totals where the
/// Fasting day switch sits, under Substances' title ("Not logged today").
/// A tap on the words opens the sheet on that day; Undo takes off only this
/// tab's flag.
struct DayMarkNotLogged: View {
  let session: UserSession
  let day: String
  /// Food's row (true) or Substances'.
  let food: Bool
  let onError: (String) -> Void
  @Environment(\.dayMarks) private var marks

  private var kinds: LogKinds { LogKinds(food: food, substances: !food) }

  var body: some View {
    HStack(spacing: 12) {
      Button {
        marks.open(day: day, fromSubstances: !food)
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          // The Fasting day switch's sizes, whose place it takes on Food.
          Text(food ? "Not logged" : "Not logged today").font(.sm)
          Text(food ? "Not counted in averages, the goal or Insights." : "Tonight isn't compared as a night with or without.")
            .font(.xs).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      Button {
        Haptic.tap()
        do {
          try session.write { try $0.countDayAgain(day: day, kinds) }
        } catch {
          onError("Couldn't save on this phone: \(error)")
        }
      } label: {
        // The Undo bar's 44 pt tap, both ways.
        Text("Undo").font(.base.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
    }
  }
}

/// Content that asks before a log from inside a sheet of its own (the mg
/// sheet): the question shows there, and nothing changes if the sheet is
/// closed without logging.
struct WithDayMarks<Content: View>: View {
  let session: UserSession
  @ViewBuilder let content: (DayMarkContext) -> Content

  var body: some View { Inner(content: content).dayMarks(session) }

  private struct Inner: View {
    let content: (DayMarkContext) -> Content
    @Environment(\.dayMarks) private var marks
    var body: some View { content(marks) }
  }
}

/// Today's card after "Not logged" (step 4): were substances logged that
/// day? The drawing's 7a on FastingQuestion's layout; Today saves the answer.
struct SubstancesTooQuestion: View {
  let day: String
  /// The day, and true for "Not logged either".
  let answer: (String, Bool) -> Void

  var body: some View {
    Section {
      VStack(alignment: .leading, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Yesterday: food not logged").fontWeight(.medium)
          Text("Substances too? Then last night isn't compared as a night with or without them.")
            .font(.sm).foregroundStyle(.secondary)
        }
        HStack(spacing: 8) {
          Button {
            answer(day, true)
          } label: {
            Text("Not logged either").frame(maxWidth: .infinity)
          }
          .buttonStyle(.chip)
          Button {
            answer(day, false)
          } label: {
            Text("They're complete").frame(maxWidth: .infinity)
          }
          .buttonStyle(.chip)
        }
      }
      .rowPadding(16)
    }
  }
}
