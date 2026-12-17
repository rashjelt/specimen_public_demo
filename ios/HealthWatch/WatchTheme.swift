// The Watch's design tokens (DESIGN.md "Apple Watch"), taken from the
// phone's: its dark colours (the Watch is always dark), the same fixed text
// sizes by the same names (8a), the phone's accent from the snapshot. A
// value changes here and in DESIGN.md in the same commit.
import HealthCore
import SwiftUI

enum WatchTheme {
  /// The phone's dark `Theme.background`.
  static let background = rgb(0x000000)
  /// The phone's dark `Theme.surface`: a box, a row, a chip.
  static let surface = rgb(0x1c1c1e)
  /// The phone's dark separator: the dashed outline of + Add exercise.
  static let separator = rgb(0x38383a)

  /// Between rows and chips, and a set's lines (the drawings' 6 pt); a set's
  /// boxes use `boxGap`.
  static let gap: CGFloat = 6
  /// A box, a row, a chip: the phone's 12 pt smaller pieces.
  static let radius: CGFloat = 12
  /// A row's text from its edge; a text line under the rows starts there too.
  static let rowInset: CGFloat = 12
  /// A set's text lines (name, last time) in from the screen's edge.
  static let textInset: CGFloat = 4
  /// The least height of anything tapped.
  static let tap: CGFloat = 44
  /// A kg, reps or RIR box: one height wherever it fits (its number and
  /// label with a little air), never the screen's spare room (the user's
  /// 2026-11-25: filling it made the boxes far too big). `boxMinHeight`
  /// only on a 40 mm Watch, so Log set still shows whole.
  static let boxHeight: CGFloat = 64
  static let boxMinHeight: CGFloat = 50
  /// The label up into the number's empty line room, so both fit `boxMinHeight`.
  static let boxLabelGap: CGFloat = -4
  /// Rest over's time starts this far inside the chevron's tap area (the
  /// glyph ends well before it), so "Set 3 of 3" fits beside it on 40 mm.
  static let accessoryPull: CGFloat = 10
  /// Between the kg, reps and RIR boxes (the user's 2026-11-25: 6 was too tight).
  static let boxGap: CGFloat = 10
  /// The least between the boxes and the button; the screen's spare room
  /// goes above and below the boxes in equal parts.
  static let boxToButton: CGFloat = 8
  /// A set's name, boxes and button in from the screen's sides (the user's
  /// 2026-11-25: the boxes nearly touched the display's edge).
  static let setSide: CGFloat = 10
  /// The top row's content in from the screen's sides, clear of the
  /// display's rounded corners (a real Watch cut what sat at 4).
  static let topRowSide: CGFloat = 14
  /// A list's buttons in from the screen's sides, so the display's rounded
  /// corners don't cut their ends when the list is scrolled to the bottom.
  static let buttonSide: CGFloat = 14
  /// A first screen's title row (its list's first row): high enough that the
  /// title's top is under the corner's curve.
  static let titleRow: CGFloat = 40
  /// The top row from the screen's top edge.
  static let topBarInset: CGFloat = 6
  /// The screen under the top row starts this far inside the row's tap
  /// area (empty under the glyph and the title): room for the boxes on 40 mm.
  static let topRowTuck: CGFloat = 6
  /// A set's name drawn this far above its place under the top row (the
  /// user's pick 2026-11-28, version 1 of 6, 12 and 18); not on a 40 mm
  /// Watch, where it already sits right under the row (the user's same day).
  static let nameLift: CGFloat = 6
  /// A 40 mm Watch's screen height, the smallest; `nameLift` only above it.
  static let smallestScreenHeight: CGFloat = 197
  /// A box's number in from its sides, so "80" in one of three boxes on
  /// 40 mm shrinks instead of touching the outline.
  static let boxValueSide: CGFloat = 4
  /// A set row's number column.
  static let setNumberWidth: CGFloat = 14
  /// Between a row's lines (a workout's name over its send state).
  static let lineGap: CGFloat = 2
  /// Room under a set's last content for the system's page dots.
  static let pageDots: CGFloat = 20
  /// The dashed outline: the phone's `.dashed` (1 pt, dash 5/4).
  static let dashWidth: CGFloat = 1
  static let dash: [CGFloat] = [5, 4]
  /// The focused box's and the chosen row's outline (the drawings' 2 pt).
  static let outline: CGFloat = 2
  /// The rest bar (the phone's 4 pt).
  static let bar: CGFloat = 4
  /// A logged set's row: the accent at 10 %, as on the phone.
  static let doneTint = 0.1
  /// `WebButtonStyle`'s pressed and disabled opacities.
  static let pressed = 0.6
  static let disabled = 0.4

  /// The phone's accent ("#rrggbb" in the snapshot), else its dark default.
  static func accent(_ hex: String?) -> Color {
    let (r, g, b) = Accent.rgb(Accent.normalizeHex(hex) ?? Accent.defaultDark)
    return Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
  }

  /// Text on an accent fill, as the phone's `Theme.onAccent`: white on the
  /// default orange (the snapshot sends its dark shade when none is picked),
  /// else white or near-black, whichever reads better.
  static func onAccent(_ hex: String?) -> Color {
    guard let h = Accent.normalizeHex(hex), h != Accent.defaultDark else { return .white }
    return Accent.labelOn(h) == Accent.labelLight ? .white : rgb(0x111111)
  }

  private static func rgb(_ v: UInt32) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
  }
}

extension EnvironmentValues {
  @Entry var onAccent: Color = .white
  /// Back from a pushed screen: the root takes the screen off its path.
  /// The one way back for the chevron and for the last set logged.
  @Entry var watchBack: () -> Void = {}
}

/// The phone's fixed sizes, the same names (DESIGN.md "Text"); `countdown`
/// is the Watch's own, for the rest screen's time.
extension Font {
  static let tiny = Font.system(size: 11)
  static let xs = Font.system(size: 12)
  static let sm = Font.system(size: 14)
  static let base = Font.system(size: 16)
  static let lg = Font.system(size: 18)
  static let xl2 = Font.system(size: 24)
  /// As large as "2:30" fits a 40 mm Watch's width (bold monospaced digits).
  static let countdown = Font.system(size: 64)
  /// A set's kg, reps and RIR numbers: dominant in their box, shrunk only
  /// when three boxes or a long value need it (the user's 2026-11-25).
  static let boxValue = Font.system(size: 34)
  /// Log set's and Un-tick's label: larger in its pill (the user's 2026-11-25).
  static let setButton = Font.system(size: 20)
}

/// The screen's one main action: accent fill, full width, capsule.
struct WatchFill: ButtonStyle {
  var font = Font.base
  @Environment(\.onAccent) private var onAccent
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(font.weight(.semibold))
      .foregroundStyle(onAccent)
      .frame(maxWidth: .infinity, minHeight: WatchTheme.tap)
      .background(.tint, in: Capsule())
      .opacity(enabled ? (configuration.isPressed ? WatchTheme.pressed : 1) : WatchTheme.disabled)
  }
}

/// A smaller action: on the surface, 12 pt corners (Skip, + Set). `pill`:
/// `WatchFill`'s capsule and text size, for Start empty workout under Start
/// workout (the user's 2026-11-29: the same shape and size as it).
struct WatchChip: ButtonStyle {
  var tinted = false
  var font = Font.sm
  var pill = false
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font((pill ? Font.base : font).weight(.semibold))
      .foregroundStyle(tinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
      .lineLimit(1)
      // A pill's text clear of its curved ends; at 16 pt "Start empty
      // workout" is wider than a 40 mm pill, so it shrinks there.
      .minimumScaleFactor(pill ? 0.6 : 1)
      .padding(.horizontal, pill ? WatchTheme.gap : 0)
      .frame(maxWidth: .infinity, minHeight: WatchTheme.tap)
      .background(
        WatchTheme.surface,
        in: pill ? AnyShape(Capsule()) : AnyShape(RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous)))
      .opacity(enabled ? (configuration.isPressed ? WatchTheme.pressed : 1) : WatchTheme.disabled)
  }
}

/// `dashedLook()` as a button, dimmed while pressed (+ New exercise).
struct WatchDashed: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.dashedLook().opacity(configuration.isPressed ? WatchTheme.pressed : 1)
  }
}

/// Text only, no shape: a destructive action in red (Delete workout).
struct WatchLink: ButtonStyle {
  var destructive = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.sm.weight(.medium))
      .foregroundStyle(destructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tint))
      .frame(maxWidth: .infinity, minHeight: WatchTheme.tap)
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? WatchTheme.pressed : 1)
  }
}

/// Every Watch list: rows as low as a tap allows. With the made-up data's
/// "/end" it opens scrolled to its end, for screenshots of what is below
/// (a Watch Simulator can't be scrolled from the command line).
/// A first screen's `title` is its first row, at the very top of the screen,
/// and scrolls away with the rows (no system bar: DESIGN.md "Apple Watch").
struct WatchList<Content: View>: View {
  var title: String?
  @ViewBuilder let content: Content

  var body: some View {
    ScrollViewReader { proxy in
      List {
        if let title {
          Text(title).font(.xl2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
            .frame(minHeight: WatchTheme.titleRow, alignment: .bottomLeading)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: WatchTheme.topRowSide, bottom: 0, trailing: WatchTheme.topRowSide))
        }
        content
        if WatchDemo.opening.atEnd { Color.clear.frame(height: 1).id("end").bareRow() }
      }
      .ignoresSafeArea(edges: title == nil ? [] : .top)
      .toolbar(title == nil ? .automatic : .hidden, for: .navigationBar)
      .environment(\.defaultMinListRowHeight, WatchTheme.tap)
      .task {
        guard WatchDemo.opening.atEnd else { return }
        try? await Task.sleep(for: .milliseconds(300))
        proxy.scrollTo("end", anchor: .bottom)
      }
    }
  }
}

extension View {
  /// Hides the system clock on every screen of the app (the user's
  /// 2026-11-25, for room in the top bar). `_statusBarHidden` is SwiftUI's
  /// unlisted modifier with no public one on watchOS, so this is the one
  /// line to remove if a watchOS update breaks it.
  func hidesSystemClock() -> some View { _statusBarHidden(true) }

  /// The phone's `.dashed`: accent text in a dashed separator outline (a
  /// NavigationLink's label, since a list's link takes no button style).
  func dashedLook() -> some View {
    font(.sm.weight(.semibold))
      .foregroundStyle(.tint)
      .frame(maxWidth: .infinity, minHeight: WatchTheme.tap)
      .overlay(
        RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous)
          .strokeBorder(WatchTheme.separator, style: StrokeStyle(lineWidth: WatchTheme.dashWidth, dash: WatchTheme.dash)))
      .contentShape(Rectangle())
  }


  /// A list row drawn by its own content: no platter, no insets.
  func bareRow() -> some View {
    listRowBackground(Color.clear).listRowInsets(EdgeInsets())
  }

  /// A list row of buttons: no platter, `buttonSide` in from the screen's sides.
  func buttonRow() -> some View {
    listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets(top: 0, leading: WatchTheme.buttonSide, bottom: 0, trailing: WatchTheme.buttonSide))
  }

  /// A line of text in a list: no platter, its text where the rows' text starts.
  func textRow() -> some View {
    listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets(top: 0, leading: WatchTheme.rowInset, bottom: 0, trailing: WatchTheme.rowInset))
  }

  /// A list row on the surface; `chosen` outlines it in the accent (the
  /// phone's chosen-template look, 18a).
  func surfaceRow(chosen: Bool = false) -> some View {
    listRowInsets(EdgeInsets(top: 0, leading: WatchTheme.rowInset, bottom: 0, trailing: WatchTheme.rowInset))
      .listRowBackground(
      RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous)
        .fill(WatchTheme.surface)
        .overlay {
          if chosen {
            RoundedRectangle(cornerRadius: WatchTheme.radius, style: .continuous)
              .strokeBorder(.tint, lineWidth: WatchTheme.outline)
          }
        })
  }
}
