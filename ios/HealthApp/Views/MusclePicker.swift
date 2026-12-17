// The muscle chips, moved out of ExercisePickerView.swift on 2026-11-26
// (workout polish step B): the muscles a set trains whole (1 set each,
// several, the first picked the main one) and the ones it trains partly, one
// group per share (¾, ½, ¼), a muscle on in at most one group. What a tap
// does: `ExerciseMuscles.togglingFull` and `toggling` (HealthCore). Used by
// `NewExerciseForm` (the picker's + New exercise) and `MusclesRow` (an
// exercise's page and the template editor); `FlowChips` also by the picker's
// equipment chips.
import HealthCore
import SwiftUI

struct MusclePicker: View {
  let value: ExerciseMuscles
  let onChange: (ExerciseMuscles) -> Void

  var body: some View {
    let full = value.full
    VStack(alignment: .leading, spacing: 6) {
      Text("Muscles trained (1 set each):").font(.xs).foregroundStyle(.secondary)
      FlowChips(items: Muscles.all, on: Set(full)) { change(value.togglingFull($0)) }
    }
    ForEach(Muscles.shareSteps, id: \.self) { step in
      VStack(alignment: .leading, spacing: 6) {
        Text("Muscles partly trained (\(Muscles.fraction(step)) set each):").font(.xs).foregroundStyle(.secondary)
        FlowChips(
          items: Muscles.all.filter { !full.contains($0) },
          on: Set(value.secondary.filter { value.share($0) == step })
        ) { change(value.toggling($0, share: step)) }
      }
    }
  }

  /// The last full muscle tapped changes nothing, so nothing is saved. A
  /// full one on or off takes its chip out of or back into the groups
  /// below, which can change their height (DESIGN.md "Motion and haptics").
  private func change(_ next: ExerciseMuscles) {
    guard next != value else { return }
    withAnimation(Motion.change) { onChange(next) }
  }
}

/// Toggle chips that wrap to the next line.
struct FlowChips: View {
  @Environment(\.onAccent) private var onAccent
  let items: [String]
  let on: Set<String>
  let toggle: (String) -> Void

  var body: some View {
    WrapLayout(spacing: 6) {
      ForEach(items, id: \.self) { m in
        Button {
          toggle(m)
        } label: {
          Text(m).font(.xs.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(on.contains(m) ? AnyShapeStyle(onAccent) : AnyShapeStyle(.secondary))
            .background(on.contains(m) ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.background), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on.contains(m) ? .isSelected : [])
      }
    }
  }
}

struct WrapLayout: Layout {
  var spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rows = arrange(proposal.width ?? .infinity, subviews)
    let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
    return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var y = bounds.minY
    for row in arrange(bounds.width, subviews) {
      var x = bounds.minX
      for i in row.items {
        let size = subviews[i].sizeThatFits(.unspecified)
        subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
        x += size.width + spacing
      }
      y += row.height + spacing
    }
  }

  private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
    var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
    var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
    for i in subviews.indices {
      let size = subviews[i].sizeThatFits(.unspecified)
      let next = current.items.isEmpty ? size.width : current.width + spacing + size.width
      if next > width && !current.items.isEmpty {
        rows.append(current)
        current = ([i], size.width, size.height)
      } else {
        current = (current.items + [i], next, max(current.height, size.height))
      }
    }
    if !current.items.isEmpty { rows.append(current) }
    return rows
  }
}
