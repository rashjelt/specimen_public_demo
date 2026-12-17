// A titled grid of equal choices, the pick an accent pill that slides
// (Substances and sleep's Substance and Metric, Eating before bed's Metric;
// the user's pick, 2026-11-27: option 1's grid with option 5's orange pill).
import SwiftUI

struct ChoiceGrid<Value: Hashable>: View {
  let title: String
  let options: [(value: Value, label: String)]
  let current: Value
  let columns: Int
  /// The card's ⓘ (How it's worked out) at the title's right, when this grid starts the card.
  var info: Binding<Bool>?
  let pick: (Value) -> Void
  @Environment(\.accent) private var accent
  @Environment(\.onAccent) private var onAccent
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var thumb
  /// The pick while it slides; the card's result follows when the slide ends.
  @State private var shown: Value?

  var body: some View {
    // Rows of `columns`; the last one padded so every cell keeps the same width.
    let rows = stride(from: 0, to: options.count, by: columns).map { Array(options[$0..<min($0 + columns, options.count)]) }
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(title).font(.sm.weight(.medium)).foregroundStyle(.secondary)
        Spacer(minLength: 8)
        if let info { InfoButton(open: info) }
      }
      VStack(spacing: 0) {
        ForEach(rows.indices, id: \.self) { i in
          HStack(spacing: 0) {
            ForEach(rows[i], id: \.value) { option in cell(option) }
            // Height 0: a filler of any height stretched its row when the pick moved there.
            ForEach(0..<(columns - rows[i].count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 0) }
          }
        }
      }
      .padding(2)
      .chipBackground(radius: 12)
    }
    .onChange(of: current) { _, new in if shown == new { shown = nil } }
  }

  private func cell(_ option: (value: Value, label: String)) -> some View {
    let on = option.value == (shown ?? current)
    return Button {
      guard !on else { return }
      // Reduce Motion: no slide, the pick and the result at once (as TemplatePills).
      if reduceMotion {
        pick(option.value)
        return
      }
      // The pill slides first, then the card works out its new result: done
      // together, that work stalled the slide halfway (2026-11-27). The card's
      // height follows on the List's curve.
      withAnimation(Motion.change, completionCriteria: .logicallyComplete) {
        shown = option.value
      } completion: {
        guard shown == option.value else { return }
        withAnimation(Motion.change) { pick(option.value) }
      }
    } label: {
      Text(option.label)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .font(.sm.weight(.medium))
        .foregroundStyle(on ? onAccent : .secondary)
        .frame(maxWidth: .infinity, minHeight: 20)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background {
          if on {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .fill(accent)
              .matchedGeometryEffect(id: "thumb", in: thumb)
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}
