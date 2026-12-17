// Value rows (DESIGN.md "Grouped value rows", 2026-11-26): Last week review on
// Today and Insights, and the night summary's cards.
import SwiftUI

/// A label and its value on the right, each with an optional grey second
/// line: `labelNote` under the label (what the value is held against,
/// "normal 58 ms"), `note` under the value (the difference, or a detail).
struct ValueRow {
  let label: String
  let value: String
  var note: String? = nil
  var labelNote: String? = nil
}

/// The line between rows inside one card, 8 pt above and below it. A
/// hairline, not `Divider`: inside a List row iOS drew the first of three
/// Dividers as nothing (seen in the Simulator, 2026-11-24).
struct Hairline: View {
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    Color(.separator).frame(height: 1 / displayScale).padding(.vertical, 8).accessibilityHidden(true)
  }
}

/// Every row the same (the user's rule, 2026-11-26): the black line on top,
/// the grey line's place under it whether or not the row has one, one
/// hairline with the same gap between all rows. So the labels are one
/// distance apart down the whole card. The groups only order the rows.
struct ValueRows: View {
  let groups: [[ValueRow]]

  var body: some View {
    let rows = groups.flatMap { $0 }
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
        if i > 0 { Hairline() }
        VStack(spacing: 1) {
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(row.label)
            Spacer(minLength: 0)
            Text(row.value).multilineTextAlignment(.trailing)
          }
          .font(.sm.weight(.medium))
          // The grey line keeps its place when empty (a space). A note with
          // nothing under the label has the row's whole width.
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(row.labelNote ?? " ")
            Spacer(minLength: 0)
            if let note = row.note { Text(note).multilineTextAlignment(.trailing) }
          }
          .font(.xs)
          .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
      }
    }
  }
}
