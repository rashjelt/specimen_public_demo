// Today's tiles and rings (moved out of TodayView.swift, 2026-11-22, to
// keep it under 400 lines).
import HealthCore
import SwiftUI

/// A Today card's title inside the card: `CardHeader`'s size in the text
/// colour, as Food's and Insights' titles inside a card (the user's pick,
/// 2026-11-28). `CardHeader` stays grey for headings above a card.
struct CardTitle: View {
  let title: String
  init(_ title: String) { self.title = title }
  var body: some View { Text(title).font(.sm.weight(.medium)) }
}

/// A label (green check once done today), one number (or a row of pills,
/// one per session of the week's goal), one short line.
struct StatTile: View {
  let label: String
  var done = false
  let value: String
  var unit: String?
  /// Done of the goal: drawn as pills with `value` small after them; VoiceOver reads "1 of 4 this week".
  var pills: (done: Int, of: Int)?
  var line: String?
  var lineColor: Color = .secondary
  let open: () -> Void
  @Environment(\.accent) private var accent

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 4) {
          Text(label).lineLimit(1)
          if done {
            Image(systemName: "checkmark").font(.xs.weight(.bold)).foregroundStyle(Color.protein)
              .accessibilityLabel("done today")
          }
        }
        .font(.xs.weight(.medium))
        if let pills {
          // A week past its goal shows every session done, the extra ones too.
          // On a hidden copy of the number, so both tiles keep one height.
          Text(value).font(.xl.bold()).hidden()
            .frame(maxWidth: .infinity)
            .overlay {
              HStack(spacing: 8) {
                HStack(spacing: 4) {
                  ForEach(0..<max(pills.done, pills.of), id: \.self) { i in
                    Capsule().fill(i < pills.done ? accent : Theme.background).frame(height: 12)
                  }
                }
                // What the pills count, as a number too ("1/4").
                Text(value).font(.sm.weight(.semibold)).foregroundStyle(.secondary).fixedSize()
              }
            }
          .accessibilityElement()
          .accessibilityLabel("\(pills.done) of \(pills.of) this week")
        } else {
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(.xl.bold())
            if let unit { Text(unit).font(.xs.weight(.medium)).foregroundStyle(.secondary) }
          }
        }
        if let line { Text(line).font(.xs).foregroundStyle(lineColor) }
      }
      .monospacedDigit()
      // Fills the row's height, so a tile whose line wraps doesn't stand taller than its neighbour.
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(12)
      .cardBackground()
      .contentShape(Rectangle())
      // A tap gesture, not a Button: two tiles share one List row, and List
      // buttons there react to the whole row.
      .onTapGesture(perform: open)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
  }
}

/// A progress ring: red when 5 % over (unless `redOver` is false, as for
/// protein); empty without a target. With `lap`, the part past the target
/// is a second lap over the first (accent, red past 5 % over), with a shadow
/// at its end, so how far over still shows; at most one extra lap.
struct Ring<Label: View>: View {
  let value: Double
  let target: Double?
  var size: CGFloat = 96
  var stroke: CGFloat = 10
  var color: Color?
  var redOver = true
  var lap = false
  @ViewBuilder let label: () -> Label
  @Environment(\.accent) private var accent

  var body: some View {
    let ratio = target.map { $0 > 0 ? value / $0 : 0 } ?? 0
    let over = redOver && OverTarget.isOver(ratio: ratio)
    let fill = color ?? accent
    let style = StrokeStyle(lineWidth: stroke, lineCap: .round)
    ZStack {
      Circle().stroke(Theme.background, lineWidth: stroke)
      Circle()
        .trim(from: 0, to: min(1, ratio))
        .stroke(over && !lap ? Color.over : fill, style: style)
        .rotationEffect(.degrees(-90))
      if lap && ratio > 1 {
        let extra = min(1, ratio - 1)
        let lapColor = over ? Color.over : fill
        Circle()
          .trim(from: 0, to: extra)
          .stroke(lapColor, style: style)
          .rotationEffect(.degrees(-90))
        // The lap's end: a dot the stroke's width, its shadow falling on the first lap ahead.
        GeometryReader { g in
          let r = (min(g.size.width, g.size.height)) / 2
          let angle = (extra * 360 - 90) * .pi / 180
          Circle()
            .fill(lapColor)
            .frame(width: stroke, height: stroke)
            .shadow(color: Theme.capShadow, radius: Theme.capShadowRadius)
            .position(x: g.size.width / 2 + r * cos(angle), y: g.size.height / 2 + r * sin(angle))
        }
      }
      VStack(spacing: 0) { label() }
    }
    .padding(stroke / 2)
    .frame(width: size, height: size)
  }
}
