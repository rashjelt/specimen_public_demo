// The rest bar at the top of a workout, moved
// out of SessionView.swift on 2026-11-12 to keep that file under 400 lines.
import HealthCore
import SwiftUI

/// A running rest: from the clock, so it's right after the phone sleeps.
struct RestRun: Equatable {
  var endAt: Double
  var total: Int
  let label: String
}

/// "Rest: Bench Press 1:12", Skip; at 0 a tap on the wrist (haptic)
/// and it stays, counting over, until the next ✓ or Close.
struct RestBar: View {
  @Binding var run: RestRun?

  var body: some View {
    if let r = run {
      TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
        let now = epochMs(ctx.date)
        RestBarContent(run: r, left: RestTimer.left(r.endAt, now), overBy: RestTimer.over(r.endAt, now), close: { run = nil })
      }
    }
  }
}

struct RestBarContent: View {
  let run: RestRun
  let left: Int
  let overBy: Int
  let close: () -> Void

  var body: some View {
    let over = left == 0
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 0) {
          Text(over ? "Rest over: \(run.label)" : "Rest: \(run.label)").font(.sm).foregroundStyle(.secondary).lineLimit(1)
          Text(over ? "+\(RestTimer.mmss(overBy))" : RestTimer.mmss(left))
            .font(.system(size: 30, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(over ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        Spacer()
        Button(over ? "Close" : "Skip", action: close).buttonStyle(.chip)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      GeometryReader { g in
        Rectangle().fill(.tint).frame(width: g.size.width * (run.total > 0 ? Double(left) / Double(run.total) : 0), height: 4)
      }
      .frame(height: 4)
    }
    .cardBackground()
    .clipShape(Theme.cardShape)
    .sensoryFeedback(.warning, trigger: over) { old, new in !old && new }
    .accessibilityElement(children: .contain)
  }
}
