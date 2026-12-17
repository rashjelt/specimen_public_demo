// Logging, one set per screen (6a): a page per exercise, swiped sideways;
// each shows one set. The numbers before Log set live in the set's page as
// its draft (`model.draft`, turned by `model.turned`), never in the row; Log
// set writes them (`model.logSet`) and moves on, as Skip set does without
// writing: forward only (`model.nextAfter`).
import HealthCore
import SwiftUI

struct LoggingView: View {
  @Environment(WatchModel.self) private var model
  @Environment(\.watchBack) private var back
  @State private var selected: String
  /// The set shown per exercise; missing: its first not logged, else its last.
  @State private var shown: [String: Int]

  init(exerciseId: String, index: Int?) {
    _selected = State(initialValue: exerciseId)
    _shown = State(initialValue: index.map { [exerciseId: $0] } ?? [:])
  }

  var body: some View {
    let sets = model.rows(selected).count
    TabView(selection: $selected) {
      ForEach(model.workout?.exerciseIds ?? [], id: \.self) { id in
        let place = place(id)
        SetPage(
          place: place, current: id == selected,
          log: { log(place, $0) }, untick: { model.untick(place) }, pick: { shown[id] = $0 }, addSet: { addSet(id) },
          skip: { moveOn(from: place) }
        )
        .tag(id)
      }
    }
    .tabViewStyle(.page)
    // The top row belongs to the screen, not to a page (`watchTopBar` keeps
    // it in front of the pages, which would take its taps). Rest over's
    // time only, beside the chevron (the user's 2026-11-25).
    .watchTopBar(sets == 0 ? "No sets" : "Set \(place(selected).index + 1) of \(sets)") {
      RestOverLine(timeOnly: true)
    }
  }

  private func place(_ id: String) -> SetPlace {
    let rows = model.rows(id)
    if let i = shown[id], rows.indices.contains(i) { return SetPlace(exerciseId: id, index: i) }
    if let next = model.nextSet(current: id), next.exerciseId == id { return next }
    return SetPlace(exerciseId: id, index: max(0, rows.count - 1))
  }

  /// False: the save failed, the set stays unlogged and the page keeps its
  /// draft (the red line shows).
  private func log(_ place: SetPlace, _ draft: SetDraft) -> Bool {
    guard model.logSet(place, draft: draft) else { return false }
    shown[place.exerciseId] = place.index
    moveOn(from: place)
    return true
  }

  /// After Log set or Skip set: forward only (`WatchGym.nextAfter`, the
  /// user's 2026-11-28), never back to a set left open earlier.
  private func moveOn(from place: SetPlace) {
    if let next = model.nextAfter(place) {
      // The exercise left opens at its first open set when swiped back to
      // (`place`), not at the set just logged or skipped.
      if next.exerciseId != place.exerciseId { shown[place.exerciseId] = nil }
      shown[next.exerciseId] = next.index
      selected = next.exerciseId
    } else {
      // No open set further on: back to the workout's list, to Finish it or
      // pick an open set (the user's 2026-11-25); a rest that runs steps
      // aside onto the list.
      back()
    }
  }

  private func addSet(_ id: String) {
    let before = model.rows(id).count
    model.addSet(id)
    if model.rows(id).count > before { shown[id] = before }
  }
}

/// One set: the exercise, its kg, reps and (Show RIR) RIR boxes, the one
/// focused turned by the crown, Log set at the screen's bottom; scrolled
/// to, the exercise's sets to pick another or un-tick one, + Set and Skip set.
struct SetPage: View {
  @Environment(WatchModel.self) private var model
  let place: SetPlace
  /// The page in front: only it takes the crown (the pages beside it are built too).
  let current: Bool
  /// Logs the draft; false when the save failed.
  let log: (SetDraft) -> Bool
  /// Un-ticks the set; its numbers come back as the draft.
  let untick: () -> SetDraft?
  let pick: (Int) -> Void
  let addSet: () -> Void
  /// Skip set: moves on as Log set does, nothing saved; the set stays open.
  let skip: () -> Void

  @FocusState private var focus: WatchGym.Field?
  /// Numbers turned before Log set; nil: `model.draft`. Kept in the page,
  /// so a crown step redraws this page only, not every exercise's.
  @State private var turned: SetDraft?
  /// The crown's reading, and its reading at the last step taken.
  @State private var crown = 0.0
  @State private var crownAt = 0.0
  /// The scroll view's visible height above the page dots: the set's first screenful.
  @State private var screenful: CGFloat = 0
  /// The set's own height: above `screenful` (40 mm with a failed save's
  /// red line) the page scrolls to its button.
  @State private var setHeight: CGFloat = 0
  /// The scroll view's bottom inset beyond the dots' room. `scrollTo` lines
  /// a view up with the inset's top, so the button's marker ends this far
  /// above the button: the button's bottom then lands on the dots.
  @State private var belowButton: CGFloat = 0
  private static let buttonEnd = "buttonEnd"
  private static let setTop = "setTop"
  /// The name's lift: none on a 40 mm Watch (the user's 2026-11-28).
  private static let nameLift: CGFloat =
    WKInterfaceDevice.current().screenBounds.height > WatchTheme.smallestScreenHeight ? -WatchTheme.nameLift : 0

  var body: some View {
    let rows = model.rows(place.exerciseId)
    let ex = model.exercise(place.exerciseId)
    let row = rows.indices.contains(place.index) ? rows[place.index] : nil
    let done = row?.done ?? false
    let draft = turned ?? model.draft(place)
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          setPart(ex: ex, row: row, done: done, draft: draft)
            .frame(minHeight: row == nil ? nil : screenful, alignment: .bottom)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { setHeight = $0 }
            .id(Self.setTop)
          // The dots' strip: the rows start below the screen's edge.
          Color.clear.frame(height: WatchTheme.pageDots)
          VStack(alignment: .leading, spacing: WatchTheme.gap) {
            setRows(rows, proxy)
            // An added set changes `place`, which clears the turned numbers;
            // a failed add keeps them.
            Button("+ Set") { addSet() }
            .buttonStyle(WatchChip(tinted: true))
            // Below every set (the user's 2026-11-28); a logged set has nothing to skip.
            if row != nil && !done {
              Button("Skip set") {
                turned = nil
                skip()
              }
              .buttonStyle(WatchChip())
            }
          }
        }
      }
      .contentMargins(.bottom, WatchTheme.pageDots, for: .scrollContent)
      // The system's bottom inset sits under the dots; without it + Set ends
      // on the dots' room as Log set does, not that far above.
      .ignoresSafeArea(edges: .bottom)
      .onScrollGeometryChange(for: [CGFloat].self) { g in
        // The container is the space under the app's top row, down to the
        // bottom inset: the dots' strip plus the margin above.
        [g.containerSize.height + g.contentInsets.bottom - WatchTheme.pageDots,
         max(0, g.contentInsets.bottom - WatchTheme.pageDots)]
      } action: { _, new in
        screenful = new[0]
        belowButton = new[1]
      }
      .defaultScrollAnchor(WatchDemo.opening.atEnd ? .bottom : nil)
      .onChange(of: setHeight > screenful + 1) { _, tall in if tall { toButton(proxy) } }
      .onChange(of: model.saveError) { _, e in if e != nil { toButton(proxy) } }
      // A set picked from the rows (or added) is drawn above them, off screen.
      .onChange(of: place) { _, _ in showSet(proxy) }
    }
    .onAppear { if current && !done { focus = .kg } }
    .onChange(of: current) { _, now in focus = now && !done ? .kg : nil }
    .onChange(of: place) { _, _ in
      turned = nil
      if current && !done { focus = .kg }
    }
    .onChange(of: done) { _, now in if current && !now { focus = .kg } }
    .onChange(of: crown) { _, new in
      // The reading follows the turn itself, so the number moves with the
      // crown; a step per `crownDetent` turned, each with its own tick.
      let steps = WatchGym.crownSteps(from: crownAt, to: new)
      guard steps != 0 else { return }
      crownAt += Double(steps) * WatchGym.crownDetent
      guard let f = focus, !done else { return }
      let next = model.turned(draft, f, steps: steps)
      // No tick at a range's end, where the number stays.
      if next != draft { WKInterfaceDevice.current().play(.click) }
      turned = next
    }
  }

  /// A set too tall for the screen (40 mm with a failure's red line) shows
  /// its button whole, the red line just above it; the name and the boxes'
  /// tops scroll out of view under the top row.
  private func toButton(_ proxy: ScrollViewProxy) {
    guard setHeight > screenful + 1, !WatchDemo.opening.atEnd else { return }
    let keep = focus ?? (current && !isDone ? .kg : nil)
    proxy.scrollTo(Self.buttonEnd, anchor: .bottom)
    // The scroll takes the focus (seen on the Simulator), and with it the crown.
    Task { focus = keep }
  }

  private var isDone: Bool {
    let rows = model.rows(place.exerciseId)
    return rows.indices.contains(place.index) && rows[place.index].done
  }

  private func showSet(_ proxy: ScrollViewProxy) {
    guard !WatchDemo.opening.atEnd else { return }
    if setHeight > screenful + 1 { toButton(proxy) } else { proxy.scrollTo(Self.setTop, anchor: .top) }
  }

  /// The first screenful: the set, its button on the screen's bottom edge
  /// (1a), so no set row peeks in under it; the name right under the top
  /// row; the boxes at their own height between the two, the spare room in
  /// equal parts above and below them (the user's 2026-11-25: boxes that
  /// filled it were far too big and touched the button).
  private func setPart(ex: WatchExercise?, row: SetRow?, done: Bool, draft: SetDraft) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(ex?.name ?? "").font(.base.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, WatchTheme.textInset)
        // Higher, not just drawn higher: the room it frees goes to the spare
        // room around the boxes, which stay centred between name and button.
        .padding(.top, Self.nameLift)
      if row != nil {
        Spacer(minLength: WatchTheme.gap)
        HStack(spacing: WatchTheme.boxGap) {
          box(.kg, draft.kg.map(SessionSets.weightText), ex?.isDumbbell == true ? "kg each" : "kg", done: done)
          box(.reps, draft.reps.map(String.init), "reps", done: done)
          if model.showRir && row?.isWarmup == false { box(.rir, draft.rir.map(String.init), "RIR", done: done) }
        }
        Spacer(minLength: WatchTheme.boxToButton)
        VStack(alignment: .leading, spacing: WatchTheme.gap) {
          // Above the button, so a failure shows where the user tapped.
          SaveErrorLine().padding(.horizontal, WatchTheme.textInset)
          Group {
            if done {
              Button("Un-tick") { if let d = untick() { turned = d } }
                .buttonStyle(WatchChip(tinted: true, font: .setButton))
            } else {
              Button("Log set") { if log(draft) { turned = nil } }
                .buttonStyle(WatchFill(font: .setButton))
                .disabled(!WatchGym.canLog(draft))
            }
          }
          // `scrollTo` lines a view's bottom up with the scroll view's bottom
          // inset, which runs under the dots: this one ends that far above the button's.
          .background(alignment: .top) { Color.clear.id(Self.buttonEnd).padding(.bottom, belowButton) }
        }
      }
    }
    .padding(.horizontal, WatchTheme.setSide)
  }

  private func box(_ field: WatchGym.Field, _ value: String?, _ label: String, done: Bool) -> some View {
    let focused = focus == field && !done
    return VStack(spacing: WatchTheme.boxLabelGap) {
      Text(value ?? "—").font(.boxValue.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
        .foregroundStyle(value == nil || done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        .padding(.horizontal, WatchTheme.boxValueSide)
      Text(label).font(.tiny).foregroundStyle(.secondary).lineLimit(1)
    }
    .frame(maxWidth: .infinity, minHeight: WatchTheme.boxMinHeight, maxHeight: WatchTheme.boxHeight)
    .background(WatchTheme.surface, in: RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous))
    .overlay {
      if focused {
        RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous).strokeBorder(.tint, lineWidth: WatchTheme.outline)
      }
    }
    .focusable(!done)
    .focused($focus, equals: field)
    .focusEffectDisabled()
    // No `by:` step and no system haptic: with a step the system holds the
    // reading back, snaps it to the next step and pauses (measured on the
    // Simulator: about 0,1 s a step), which lagged behind the turn. Free,
    // the reading comes every frame; `crownSteps` counts the steps.
    .digitalCrownRotation(
      $crown, from: -100_000, through: 100_000, sensitivity: .low, isContinuous: false,
      isHapticFeedbackEnabled: false)
    .onTapGesture { if !done { focus = field } }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label): \(value ?? "none")")
    .accessibilityHint(done ? "" : "Turn the Digital Crown to change it")
  }

  /// The exercise's sets: a logged one tinted with its numbers, the others
  /// their grey numbers (`WatchModel.draft`: last time's, else the set
  /// above's); the one shown outlined; a tap shows that set.
  private func setRows(_ rows: [SetRow], _ proxy: ScrollViewProxy) -> some View {
    VStack(spacing: WatchTheme.gap) {
      ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
        let numbers = model.draft(SetPlace(exerciseId: place.exerciseId, index: i))
        let text =
          numbers.kg == nil && numbers.reps == nil
          ? "—" : "\(numbers.kg.map(SessionSets.weightText) ?? "—") kg × \(numbers.reps.map(String.init) ?? "—")"
        // The set shown tapped again doesn't change `place`, so it scrolls here too.
        Button {
          turned = nil
          pick(i)
          if i == place.index { showSet(proxy) }
        } label: {
          HStack(spacing: WatchTheme.gap) {
            Text("\(i + 1)").font(.xs).foregroundStyle(.secondary).frame(width: WatchTheme.setNumberWidth, alignment: .leading)
            Text(text)
              .font(.sm.weight(r.done ? .semibold : .regular)).monospacedDigit()
              .foregroundStyle(r.done ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            Spacer(minLength: 0)
            if r.done { Image(systemName: "checkmark").font(.xs.weight(.bold)).foregroundStyle(.tint) }
          }
          .padding(.horizontal, WatchTheme.rowInset)
          .frame(minHeight: WatchTheme.tap)
          .background(
            r.done ? AnyShapeStyle(.tint.opacity(WatchTheme.doneTint)) : AnyShapeStyle(WatchTheme.surface),
            in: RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous))
          .overlay {
            if i == place.index {
              RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous).strokeBorder(.tint, lineWidth: WatchTheme.outline)
            }
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Set \(i + 1): \(text)\(r.done ? ", logged" : "")")
      }
    }
    .padding(.top, WatchTheme.gap)
  }
}
