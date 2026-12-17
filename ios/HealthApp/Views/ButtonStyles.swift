// Specimen's buttons and segmented control, shared by every screen
// (Shared.swift has the list, the cards and the sheet pieces).
import SwiftUI

/// Specimen's buttons, each in one place:
/// - `.accentFill`: the main action of a screen, full width (+ Add food);
///   `.accentFillLarge` in 18 pt (Start a night out); `.accentFillInCard`
///   a smaller one at the bottom of a card (Save targets, Save
///   profile). A form screen's own main action is `thumbAction` instead.
/// - `.card`: a secondary action that is its own card (Suggest a meal, Log &
///   save as meal; red when destructive: a logged meal's Delete).
/// - `.pill`: a small button on a title line (Insights, Substances' Library); Food's tools are in `MoreMenu`.
/// - `.round`: a round − / + (on the background colour, accent sign).
/// - `.roundAccent`: a round + filled with the accent (log a saved meal).
/// - `.dashed`: adds something new to a group (+ Drink, + Add to AM, + Add
///   exercise): a dashed outline, so it doesn't look like
///   one of the group's own buttons.
/// - `.chip`: a small button inside a card (the background colour; red
///   when destructive), `.chipAccent` the same filled with the accent.
struct WebButtonStyle: ButtonStyle {
  enum Kind {
    case accentFill, accentFillInCard, accentFillLarge, card, dashed, pill, round, roundAccent, chip, chipAccent
  }
  let kind: Kind
  @Environment(\.accent) private var accent
  @Environment(\.onAccent) private var onAccent
  @Environment(\.isEnabled) private var enabled
  private let roundSize: CGFloat = 32
  private let roundAccentSize: CGFloat = 40

  func makeBody(configuration: Configuration) -> some View {
    label(configuration.label, destructive: configuration.role == .destructive)
      .opacity(configuration.isPressed ? 0.6 : enabled ? 1 : 0.4)
      .contentShape(Rectangle())
  }

  @ViewBuilder private func label(_ label: Configuration.Label, destructive: Bool) -> some View {
    switch kind {
    case .accentFill:
      label.font(.base.weight(.semibold)).foregroundStyle(onAccent)
        .frame(maxWidth: .infinity, minHeight: 24).padding(.horizontal, 20).padding(.vertical, 14)
        .background(accent, in: Theme.cardShape)
    case .accentFillInCard:
      label.font(.sm.weight(.semibold)).foregroundStyle(onAccent)
        .frame(maxWidth: .infinity, minHeight: 20).padding(.vertical, 10)
        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    case .accentFillLarge:
      label.font(.lg.weight(.semibold)).foregroundStyle(onAccent)
        .frame(maxWidth: .infinity, minHeight: 28).padding(.vertical, 16)
        .background(accent, in: Theme.cardShape)
    case .card:
      label.font(.sm.weight(.semibold)).foregroundStyle(destructive ? Color.red : accent)
        .frame(maxWidth: .infinity, minHeight: 20).padding(.vertical, 12)
        .background(Theme.surface, in: Theme.cardShape)
    case .dashed:
      label.font(.sm.weight(.semibold)).foregroundStyle(accent)
        .frame(maxWidth: .infinity, minHeight: 20).padding(.vertical, 12)
        .overlay(Theme.cardShape.strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4])).foregroundStyle(Color(.separator)))
    case .pill:
      label.font(.sm.weight(.medium)).foregroundStyle(accent)
        .frame(minHeight: 20).padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    case .round:
      label.font(.base.weight(.semibold)).foregroundStyle(accent)
        .frame(width: roundSize, height: roundSize)
        .background(Theme.background, in: Circle())
    case .roundAccent:
      label.font(.xl.weight(.semibold)).foregroundStyle(onAccent)
        .frame(width: roundAccentSize, height: roundAccentSize)
        .background(accent, in: Circle())
    case .chip:
      label.font(.sm.weight(.semibold)).foregroundStyle(destructive ? Color.red : Color.primary)
        .frame(minHeight: 20).padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    case .chipAccent:
      label.font(.sm.weight(.semibold)).foregroundStyle(onAccent)
        .frame(minHeight: 20).padding(.horizontal, 12).padding(.vertical, 8)
        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
  }
}

extension ButtonStyle where Self == WebButtonStyle {
  static var accentFill: WebButtonStyle { WebButtonStyle(kind: .accentFill) }
  static var accentFillInCard: WebButtonStyle { WebButtonStyle(kind: .accentFillInCard) }
  static var accentFillLarge: WebButtonStyle { WebButtonStyle(kind: .accentFillLarge) }
  static var card: WebButtonStyle { WebButtonStyle(kind: .card) }
  static var dashed: WebButtonStyle { WebButtonStyle(kind: .dashed) }
  static var pill: WebButtonStyle { WebButtonStyle(kind: .pill) }
  static var round: WebButtonStyle { WebButtonStyle(kind: .round) }
  static var roundAccent: WebButtonStyle { WebButtonStyle(kind: .roundAccent) }
  static var chip: WebButtonStyle { WebButtonStyle(kind: .chip) }
  static var chipAccent: WebButtonStyle { WebButtonStyle(kind: .chipAccent) }}

/// Specimen's segmented control. On the background (Food's Day / Week /
/// Month): the choices on the surface, the chosen one filled with the
/// accent. Inside a card (`inCard`): the choices on the background, the
/// chosen one on the surface (Body's range, the settings).
struct WebSegmented<Value: Hashable>: View {
  @Binding var selection: Value
  let options: [(value: Value, label: String)]
  var inCard = false
  @Environment(\.accent) private var accent
  @Environment(\.onAccent) private var onAccent
  @Namespace private var thumb

  var body: some View {
    HStack(spacing: 0) {
      ForEach(options, id: \.value) { option in
        let on = option.value == selection
        Button {
          guard option.value != selection else { return }
          // The selection slides across as iOS's own segmented control (2026-11-11).
          withAnimation(Motion.change) { selection = option.value }
        } label: {
          Text(option.label)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(on ? (inCard ? Color.primary : onAccent) : .secondary)
            .frame(maxWidth: .infinity, minHeight: 20)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .background {
              if on {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                  .fill(inCard ? Theme.surface : accent)
                  .shadow(color: .black.opacity(inCard ? 0.15 : 0), radius: 1, y: 1)
                  .matchedGeometryEffect(id: "thumb", in: thumb)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .font(.sm.weight(.medium))
    .padding(2)
    .background(inCard ? Theme.background : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
  }
}
