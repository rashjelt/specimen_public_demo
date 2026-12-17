// Hours fields for when a dose counts as late (late doses plan step 2,
// 2026-11-25): a supplement's Late within and Half-life, and a nicotine
// product's Late within on its edit card. Their look (2026-11-26, your
// pick 2a): a row with a grey line under its label and the number in a
// grey box, its unit inside the box.
import HealthCore
import SwiftUI

enum BoxFieldMetrics {
  /// An hours box: room for "100.5 h", the widest half-life.
  static let hoursWidth: CGFloat = 84
  /// A strength box: room for "99999.99".
  static let strengthWidth: CGFloat = 110
  static let padX: CGFloat = 12
  static let padY: CGFloat = 10
  /// A row with a box in it: a 44 pt tap.
  static let rowHeight: CGFloat = 44
}

/// A number typed into a grey box inside a card, its unit after it in the
/// box. A tap anywhere on the box, the unit too, starts typing.
struct BoxField: View {
  @Binding var text: String
  var placeholder = "–"
  var unit: String? = nil
  let width: CGFloat
  let label: String
  @FocusState private var focused: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      TextField(placeholder, text: $text)
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.trailing)
        .font(.base.weight(.semibold))
        .monospacedDigit()
        .focused($focused)
        .accessibilityLabel(label)
      if let unit { Text(unit).font(.sm).foregroundStyle(.secondary).accessibilityHidden(true) }
    }
    .padding(.horizontal, BoxFieldMetrics.padX)
    .padding(.vertical, BoxFieldMetrics.padY)
    .frame(width: width)
    .chipBackground(radius: 12)
    .contentShape(Rectangle())
    .onTapGesture { focused = true }
  }
}

/// "Late within / Hours before sleep…  [ 6 h ]": the label 16 pt regular as
/// every row title on these cards, a grey line under it, the hours in a box
/// on the right.
struct HoursFieldRow: View {
  let title: String
  let note: String
  @Binding var text: String
  var placeholder = "–"

  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(.base)
        // Wraps: beside the box it has room for about 38 letters a line.
        Text(note).font(.xs).foregroundStyle(.primary.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      BoxField(text: $text, placeholder: placeholder, unit: "h", width: BoxFieldMetrics.hoursWidth, label: "\(title), hours")
    }
    .frame(minHeight: BoxFieldMetrics.rowHeight)
  }
}

/// The words of the Late within row, the same on a supplement and a
/// nicotine product.
enum LateWithinText {
  static let title = "Late within"
  static let note = "Hours before sleep that one dose counts as late"
}

/// A nicotine product's Late within: empty keeps the default, shown as the
/// placeholder and never saved into the row.
struct NicotineLateWithinSection: View {
  @Binding var text: String

  /// The hours to save (nil = the default) and the message that holds Save back.
  static func typed(_ text: String) -> (value: Double?, error: String?) {
    AffectsSleep.typedHours(text, check: LoggedInput.sleepHoursError)
  }

  var body: some View {
    Section {
      HoursFieldRow(title: LateWithinText.title, note: LateWithinText.note, text: $text, placeholder: Format.kg(Marks.nicotineHours))
    } footer: {
      if let e = Self.typed(text).error { CardFooter { Text(e).foregroundStyle(.red) } }
    }
  }
}
