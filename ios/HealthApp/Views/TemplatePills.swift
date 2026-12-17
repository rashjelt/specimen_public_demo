// Gym's template pills (2026-11-25): equal-width pills straight on the
// background, 4 to a row, the + in its own dashed pill right after the last
// one, and the tap's glide (picked from three tried side by side). The
// Archived templates row under Hard sets per muscle.
import HealthData
import SwiftUI

/// The template names as pills of one width, so the rows line up (the
/// user's "symmetric", 2026-11-25): 4 to a row, a 40 pt + right after the
/// last. The chosen one is filled with the accent in white, the others
/// white with normal text. A tap sinks the pill in, ticks, and one fill
/// glides over to it; the fill and the white are drawn apart from the
/// buttons so the fill can move across the pills.
struct TemplateChips: View {
  /// The templates not archived.
  let templates: [TrainTemplate]
  let chosenId: String?
  let pick: (String) -> Void
  let new: () -> Void
  @Environment(\.accent) private var accent
  @Environment(\.onAccent) private var onAccent
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var width: CGFloat = 0
  /// The pill the fill glides to, set inside the glide; the pick itself
  /// runs outside it, and its caller animates it with `Motion.change`.
  /// With the pick inside the glide, the card below changed height along
  /// the glide's curve, not the List's, while its text swapped at once,
  /// so it jerked; with no animation at all the page snapped (your finds,
  /// 2026-11-25; DESIGN.md, Motion). Nil: follow `chosenId`.
  @State private var shownId: String?
  /// The pill under the finger; `plusIndex` for the +.
  @State private var pressed: Int?
  private let perRow = 4
  private let gap: CGFloat = 8
  private let plusWidth: CGFloat = 40
  private let height: CGFloat = 36
  private let pressScale: CGFloat = 0.92
  private let plusIndex = -1
  private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

  var body: some View {
    // A header, not a row: the List clips every row to the card's 26 pt
    // corners even without a background, which cut the first pill's left
    // corners and the +'s right edge (your find, 2026-11-25).
    Section {
    } header: {
      ZStack(alignment: .topLeading) {
        ForEach(templates.indices, id: \.self) { i in
          shape.fill(Theme.surface).frame(width: cell, height: height).scaleEffect(scale(i)).offset(at(i))
        }
        if let chosen = chosenIndex {
          shape.fill(accent).frame(width: cell, height: height).scaleEffect(scale(chosen)).offset(at(chosen))
        }
        ForEach(Array(templates.enumerated()), id: \.element.id) { i, t in pill(i, t) }
        Button(action: new) {
          Text("+")
            .font(.base.weight(.medium))
            .foregroundStyle(accent)
            .frame(width: plusWidth, height: height)
            // On the background with a grey dashed outline (kept over a
            // white pill, 2026-11-25), as the app's other "add" outlines.
            .overlay(shape.strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(Color(.separator)))
            .contentShape(shape)
        }
        .buttonStyle(PillPressStyle { pressed = $0 ? plusIndex : nil })
        .scaleEffect(scale(plusIndex))
        .offset(plusAt)
        .accessibilityLabel("New template")
      }
      .animation(Motion.pillPress, value: pressed)
      .frame(maxWidth: .infinity, minHeight: totalHeight, alignment: .topLeading)
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      // Chosen elsewhere (a new template, the editor): follow it.
      .onChange(of: chosenId) { _, new in if shownId != new { shownId = nil } }
      .font(.base)
      .textCase(nil)
      .listRowInsets(EdgeInsets())
      // The template card's 8 pt (to its Start buttons) also pulled it up
      // to the pills; this keeps the pills 16 pt above it.
      .padding(.bottom, Self.cardGapRestore)
    }
  }

  static let cardGapRestore: CGFloat = 8

  private func pill(_ i: Int, _ t: TrainTemplate) -> some View {
    let on = i == chosenIndex
    return Button {
      guard !on else { return }
      Haptic.tap()
      withAnimation(reduceMotion ? nil : Motion.pillGlide) { shownId = t.id }
      pick(t.id)
    } label: {
      Text(t.name)
        .font(.sm.weight(on ? .semibold : .medium))
        .foregroundStyle(on ? onAccent : Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 6)
        .frame(width: cell, height: height)
        .contentShape(shape)
    }
    .buttonStyle(PillPressStyle { p in pressed = p ? i : (pressed == i ? nil : pressed) })
    .scaleEffect(scale(i))
    .offset(at(i))
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  private var chosenIndex: Int? {
    let id = shownId ?? chosenId
    return templates.firstIndex { $0.id == id }
  }
  private var cell: CGFloat { max(0, (width - plusWidth - gap * CGFloat(perRow)) / CGFloat(perRow)) }
  private func at(_ i: Int) -> CGSize {
    CGSize(width: CGFloat(i % perRow) * (cell + gap), height: CGFloat(i / perRow) * (height + gap))
  }
  /// Right after the last template: on its row, or in the narrow last
  /// column when that row is full.
  private var plusAt: CGSize {
    let n = templates.count
    if n > 0, n % perRow == 0 {
      return CGSize(width: CGFloat(perRow) * (cell + gap), height: CGFloat(n / perRow - 1) * (height + gap))
    }
    return at(n)
  }
  private func scale(_ i: Int) -> CGFloat { pressed == i ? pressScale : 1 }
  private var totalHeight: CGFloat {
    let rows = max(1, (templates.count + perRow - 1) / perRow)
    return CGFloat(rows) * height + CGFloat(rows - 1) * gap
  }
}

/// Tells the pills which one is under the finger, so its white and fill
/// sink in with it; wakes the Taptic Engine on the press.
private struct PillPressStyle: ButtonStyle {
  let onPress: (Bool) -> Void

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.onChange(of: configuration.isPressed) { _, p in
      onPress(p)
      if p { Haptic.prepare() }
    }
  }
}

/// Under Hard sets per muscle, when any template is archived: Archived
/// templates with how many, to their screen (2026-11-25, off the pill row).
struct ArchivedTemplatesRow: View {
  let count: Int
  let open: () -> Void

  var body: some View {
    if count > 0 {
      Section {
        Button(action: open) {
          HStack {
            Text("Archived templates").fontWeight(.medium).foregroundStyle(Color.primary)
            Spacer()
            Text("\(count)").font(.sm).foregroundStyle(.secondary).monospacedDigit()
            ScreenChevron()
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowPadding(14)
        // Under Hard sets on Gym: hides while it only peeks over the bar.
        .peekHidden()
      }
    }
  }
}
