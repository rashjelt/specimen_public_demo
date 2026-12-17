// Rest (the drawing's Rest): the phone's rest bar as a whole screen, over
// every other screen while the time runs down. From the clock, so it is
// right after the wrist goes down. At 0 a tap on the wrist and the screen
// steps aside: the next set shows, with "+0:15" counting in its top bar (and
// "Rest over: +0:15" on the workout's list) until that set is logged (the
// phone's RestBar counts over the same way).
import HealthCore
import SwiftUI

struct RestView: View {
  @Environment(WatchModel.self) private var model
  /// The bar's whole length: the time left when rest starts, as the phone's.
  @State private var total = 0

  var body: some View {
    if let end = model.restEndsAt {
      TimelineView(.periodic(from: Self.ticks(end), by: 1)) { ctx in
        let left = RestTimer.left(Self.ms(end), Self.ms(ctx.date))
        Group {
          if left > 0 {
            RestContent(left: left, total: max(total, left), close: model.skipRest)
          } else {
            Color.clear.allowsHitTesting(false)
          }
        }
        // Only as the time runs out in front: with the wrist down the recording taps (WorkoutRun).
        .sensoryFeedback(.warning, trigger: left == 0) { old, new in
          !old && new && WatchGym.restScreenTaps(end: end, now: Date())
        }
      }
      .onAppear { total = RestTimer.left(Self.ms(end), Self.ms(Date())) }
      // A new end is a new rest (Log set): the bar starts full again.
      .onChange(of: end) { _, new in total = RestTimer.left(Self.ms(new), Self.ms(Date())) }
    }
  }

  static func ms(_ d: Date) -> Double { d.timeIntervalSince1970 * 1000 }

  /// Once a second, on the second the countdown turns (the end's own fraction).
  static func ticks(_ end: Date) -> Date { end.addingTimeInterval(-3600) }
}

/// The time as large as fits with the bar and Skip (no line over it: the
/// user's 2026-11-25).
struct RestContent: View {
  let left: Int
  let total: Int
  let close: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: WatchTheme.gap) {
      Text(RestTimer.mmss(left))
        .font(.countdown.weight(.bold)).monospacedDigit()
        .frame(maxWidth: .infinity)
        .lineLimit(1).minimumScaleFactor(0.7)
      GeometryReader { g in
        ZStack(alignment: .leading) {
          Capsule().fill(WatchTheme.surface)
          Capsule().fill(.tint).frame(width: g.size.width * (total > 0 ? Double(left) / Double(total) : 0))
        }
      }
      .frame(height: WatchTheme.bar)
      Spacer(minLength: WatchTheme.gap)
      // Alone, the chip fills the row the two chips shared (the user's pick, 2026-11-29).
      Button("Skip", action: close).buttonStyle(WatchChip())
    }
    .padding(.horizontal, WatchTheme.gap)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(WatchTheme.background.ignoresSafeArea())
    .accessibilityElement(children: .contain)
  }
}

/// Rest over in the accent, from rest's end until the next set is logged:
/// "Rest over: +0:15" as a line on the workout's list; `timeOnly` "+0:15",
/// the set's top bar beside the back chevron (the user's 2026-11-25).
struct RestOverLine: View {
  @Environment(WatchModel.self) private var model
  var timeOnly = false

  var body: some View {
    if let end = model.restEndsAt {
      TimelineView(.periodic(from: RestView.ticks(end), by: 1)) { ctx in
        let over = "+\(RestTimer.mmss(RestTimer.over(RestView.ms(end), RestView.ms(ctx.date))))"
        if ctx.date > end {
          // Beside the chevron, the top row title's size (the user's 2026-11-29).
          Text(timeOnly ? over : "Rest over: \(over)").font((timeOnly ? Font.base : .sm).weight(.semibold))
            .monospacedDigit().foregroundStyle(.tint)
            .lineLimit(1)
            .accessibilityLabel("Rest over: \(over)")
        }
      }
    }
  }
}
