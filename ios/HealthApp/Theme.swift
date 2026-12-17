// Design tokens. The background, surface, text and separator colours are
// Apple's grouped-list colours in their base level: iOS draws a sheet's
// list one step lighter ("elevated", #1c1c1e on #2c2c2e in dark mode), so
// Specimen sets the base values everywhere, a tab or a sheet, to look the same. The accent is the one token of its own.
import HealthCore
import SwiftUI
import UIKit

enum Theme {
  /// The accent from profile.accent_color, the same in both modes, or
  /// the default orange: AccentColor in the asset catalogue
  /// (#e8590c light, #ff6b1a dark).
  static func accent(_ stored: String?) -> Color {
    guard let hex = Accent.normalizeHex(stored) else { return .accentColor }
    let (r, g, b) = Accent.rgb(hex)
    return Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
  }

  /// The text on an accent fill (white, or
  /// near-black on a pale accent; Accent.labelOn). Nil is the default orange.
  static func onAccent(_ stored: String?) -> Color {
    guard let hex = Accent.normalizeHex(stored) else { return .white }
    return Accent.labelOn(hex) == Accent.labelLight ? .white : Color(white: 0x11 / 255)
  }

  /// Nonisolated with a @Sendable provider: SwiftUI resolves a dynamic
  /// colour on its background render thread, and a main-actor closure there
  /// traps (the crash on Insights → Substances and sleep, 2026-11-10).
  nonisolated private static func mode(light: UInt32, dark: UInt32) -> Color {
    func ui(_ rgb: UInt32) -> UIColor {
      UIColor(
        red: CGFloat((rgb >> 16) & 0xff) / 255, green: CGFloat((rgb >> 8) & 0xff) / 255,
        blue: CGFloat(rgb & 0xff) / 255, alpha: 1)
    }
    let l = ui(light)
    let d = ui(dark)
    return Color(UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? d : l })
  }

  /// Behind the cards.
  static let background = mode(light: 0xf2f2f7, dark: 0x000000)
  /// A card, a pill, a field, the segmented control.
  static let surface = mode(light: 0xffffff, dark: 0x1c1c1e)
  /// The hard-sets band on Gym, from 10 to the end of the scale (19,
  /// 2026-11-24): the green at 15 % on the light
  /// track, at 45 % on the dark one (at 15 % it all but vanished on black,
  /// you found, 2026-11-11). Opaque, the same as drawn over the track.
  static let goalBand = mode(light: 0xd5e6e2, dark: 0x164a31)
  /// A muscle on track on Train: a lighter, less saturated green than
  /// Color.protein's #30a46c (2026-11-12, a first value; the user tunes it on the phone).
  static let onTrack = mode(light: 0x6cbf98, dark: 0x4fa37c)
  /// The corners of anything card-sized (a full-width button, a substance
  /// button): the same as the list's own cards, so a button alone in its
  /// section and two stacked in one (+ Add food over Suggest a meal) both
  /// have four equal corners. The list clips a section to this shape.
  static let cardRadius: CGFloat = 26
  static var cardShape: RoundedRectangle { RoundedRectangle(cornerRadius: cardRadius, style: .continuous) }
  /// The shadow at the leading end of a ring's second lap, so the lap shows
  /// where it overlaps the first (2026-11-23).
  static let capShadow = Color.black.opacity(0.25)
  static let capShadowRadius: CGFloat = 2
}

/// One motion for the whole app (your choice, 2026-11-11): iOS's own
/// no-bounce spring (`.smooth`, SwiftUI's default since iOS 17, the one its
/// lists use). Opening takes a little longer than closing, as research on
/// interface motion advises (NN/g: entering things a bit slower than leaving).
enum Motion {
  /// An open/close row: 0.3 s to open, 0.25 s to close. Inside a `List`
  /// (every `CardList`) iOS runs a row insertion at its own length and
  /// ignores this one, so content taller than a page gets its own screen
  /// instead (`docs/own-screens-plan.md`).
  static func openClose(opening: Bool) -> Animation { .smooth(duration: opening ? 0.3 : 0.25) }
  /// Rows added, removed or swapped in place (an ingredient, the picker),
  /// and any tap that makes a row taller or shorter. Inside a `List`
  /// (every `CardList`) it is the only curve for that: the List moves its
  /// rows on this spring. With no animation the page under the row snaps;
  /// on another curve the row's content and the rows around it move
  /// apart, so the card jerks (Gym's template pick, 2026-11-25).
  static let change: Animation = .smooth(duration: 0.3)
  /// Content that opens inside its opener's own row (the picker's chips,
  /// How to measure, a switch's settings). The List sizes such a row at
  /// once, and an animated change then started from the old content
  /// centred in the new height: the title dropped and came back (recorded
  /// 2026-11-26). So the state changes with no animation and only what
  /// appears fades in, on this; the chevron turns on its own (`Chevron`).
  /// Closing removes it at once, as the row shrinks at once: a fade-out
  /// would draw over the row below.
  static let appear: AnyTransition = .asymmetric(insertion: .opacity.animation(change), removal: .identity)
  /// A title whose words change (Food's Today, Week of, November): the
  /// old words fade out, then the new ones in at the same place, 0.3 s in
  /// all. A plain crossfade left the old words beside the new (your find,
  /// 2026-11-24). Ease in-out, not `.smooth`: its long tail still showed the
  /// old words faintly as the new ones came in.
  static let textSwap: AnyTransition = .asymmetric(
    insertion: .opacity.animation(.easeInOut(duration: 0.15).delay(0.15)),
    removal: .opacity.animation(.easeInOut(duration: 0.15)))

  /// Gym's template pills (2026-11-25, the glide picked from three tried
  /// side by side): iOS's own deceleration (fast off the start, soft
  /// landing, no bounce). Only for what moves inside a row (the fill):
  /// a state change that resizes a row or adds one runs in its own
  /// `withAnimation(Motion.change)`.
  static let pillGlide: Animation = .timingCurve(0.32, 0.72, 0, 1, duration: 0.38)
  /// A pill sinking in under the finger.
  static let pillPress: Animation = .smooth(duration: 0.12)

  /// The round checkmark (`CheckCircle`) filling or emptying.
  static let checkFill: Animation = .easeOut(duration: 0.15)
  /// Its small pop as it fills: up to this scale on a snappy spring, then
  /// back to 1 on a smooth one; none emptying, none with Reduce Motion.
  static let checkPop = (scale: 1.18, up: 0.12, back: 0.22)

  /// A card that only peeks over the tab bar fading out or back in
  /// (`PeekHidden`, the user's pick 2026-11-29: slower than a row change,
  /// so the hide is barely noticed).
  static let peekFade: Animation = .easeInOut(duration: 0.6)
  /// How long the page stays still before peeking cards hide again
  /// (the user's rule 2026-11-29).
  static let peekQuiet: Duration = .seconds(4)

  /// Opens or closes with the matching duration. A binding, not `inout`:
  /// an `inout` @State is written back after the call returns, outside the
  /// animation, so every card opened in one jump (your find, 2026-11-23).
  @MainActor static func toggle(_ open: Binding<Bool>) {
    withAnimation(openClose(opening: !open.wrappedValue)) { open.wrappedValue.toggle() }
  }
}

/// One haptic for the app's ticks and logging buttons: iOS's selection
/// tick, the short click of its pickers (2026-11-12; the soft impact of
/// 2026-11-11 felt sluggish). The same tick both ways. Apple's HIG: short
/// haptics for discrete events, matched to the animation, not overused;
/// iOS's System Haptics switch turns them off.
@MainActor enum Haptic {
  private static let tick = UISelectionFeedbackGenerator()
  /// Plays the tick, then keeps the Taptic Engine ready for the next one:
  /// prepared, it skips its wake-up delay (it stays ready a few seconds).
  static func tap() {
    tick.selectionChanged()
    tick.prepare()
  }
  /// Wakes the Taptic Engine ahead of a likely tap (a list appearing, a press).
  static func prepare() { tick.prepare() }
}

/// A button that presses in a little, with the tick (the Substances buttons).
struct PressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.smooth(duration: 0.15), value: configuration.isPressed)
      .onChange(of: configuration.isPressed) { _, pressed in if pressed { Haptic.prepare() } }
  }
}

extension ButtonStyle where Self == PressStyle {
  static var press: PressStyle { PressStyle() }
}

extension EnvironmentValues {
  /// The accent as a Color, for places that need one (fills, charts, a
  /// colour parameter); `.tint` covers foreground styles. `Color.accentColor`
  /// is always the asset's orange and ignores the accent picked in Settings,
  /// so views read this instead.
  @Entry var accent: Color = .accentColor
  /// The text on an accent fill (`Theme.onAccent`).
  @Entry var onAccent: Color = .white
}
