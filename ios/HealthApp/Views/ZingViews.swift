// The sparkle on a supplement's tick (2026-11-13): dots burst from the round
// checkmark as it fills, on Today and Substances. Its switch, the dots'
// colour and a circle to try it are in Settings → Appearance. The geometry
// is HealthCore's `Zing`; this file draws it and holds the settings.
import HealthCore
import SwiftUI

/// The sparkle's settings, kept on this phone (UserDefaults, like the photo
/// reminder's switch): how this phone draws a tick, nothing the server or
/// an analysis uses, so no profile column and no sync.
enum ZingSetting {
  static let onKey = "zing.on"
  /// "#rrggbb", or empty for the default.
  static let colorKey = "zing.color"
  /// Settings → Sparkle strength: Zing.strengths (how far the dots fly), 1
  /// by default.
  static let strengthKey = "zing.strength"

  /// The dots' colour. The default is white in dark mode and the accent in
  /// light mode, where white dots wouldn't show on the white card.
  static func color(_ stored: String, scheme: ColorScheme, accent: Color) -> Color {
    if Accent.normalizeHex(stored) != nil { return Theme.accent(stored) }
    return scheme == .dark ? .white : accent
  }
}

/// The burst itself, laid over a `CheckCircle`: it plays once each time
/// `on` turns true, never when it turns false or as a ticked row appears.
/// Nothing is drawn at rest, with the setting off, or with iOS's Reduce
/// Motion on.
struct ZingBurst: View {
  let on: Bool
  /// The circle's radius.
  var radius: Double = 14
  @AppStorage(ZingSetting.onKey) private var enabled = true
  @AppStorage(ZingSetting.colorKey) private var stored = ""
  @AppStorage(ZingSetting.strengthKey) private var strength = 1.0
  @Environment(\.accent) private var accent
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// While the burst plays: its row drawn above the rows around it.
  @State private var lifted = false

  var body: some View {
    if enabled && !reduceMotion {
      let color = ZingSetting.color(stored, scheme: scheme, accent: accent)
      let radius = radius
      let strength = strength
      let side = 2 * Zing.extent(circleRadius: radius, strength: strength)
      Color.clear
        // At rest the value is 1 (over); a tick jumps it to 0 and runs it to 1.
        .keyframeAnimator(initialValue: 1.0, trigger: on) { content, progress in
          content.overlay {
            if progress < 1 {
              Canvas { context, size in
                for dot in Zing.dots(at: progress, circleRadius: radius, strength: strength) {
                  let box = CGRect(
                    x: size.width / 2 + dot.x - dot.radius, y: size.height / 2 + dot.y - dot.radius,
                    width: 2 * dot.radius, height: 2 * dot.radius)
                  context.opacity = dot.opacity
                  context.fill(Path(ellipseIn: box), with: .color(color))
                }
              }
              .frame(width: side, height: side)
            }
          }
        } keyframes: { _ in
          KeyframeTrack(\.self) {
            if on {
              MoveKeyframe(0.0)
              LinearKeyframe(1.0, duration: Zing.seconds)
            } else {
              LinearKeyframe(1.0, duration: 0.01)
            }
          }
        }
        .background(LiftRow(lifted: lifted))
        .onChange(of: on) { _, ticked in
          guard ticked else { return }
          lifted = true
          Task {
            try? await Task.sleep(for: .seconds(Zing.seconds + 0.05))
            lifted = false
          }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}

/// A strong sparkle flies over the rows above and below (2026-11-18). A
/// List draws each row as its own cell, and the next row's cell would
/// cover the dots, so the ticked row's cell is raised while they fly.
private struct LiftRow: UIViewRepresentable {
  let lifted: Bool

  func makeUIView(context: Context) -> UIView {
    let view = UIView()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: UIView, context: Context) {
    var cell = view.superview
    while let v = cell, !(v is UICollectionViewCell) { cell = v.superview }
    cell?.layer.zPosition = lifted ? 1 : 0
  }
}

/// Settings → App appearance: the sparkle's switch and, while it's on, its
/// strength (a slider; letting go plays the try-it circle), the dots' colour
/// (the system colour picker, as for the accent) and a circle to try it.
struct ZingSettingsRows: View {
  @AppStorage(ZingSetting.onKey) private var enabled = true
  @AppStorage(ZingSetting.colorKey) private var stored = ""
  @AppStorage(ZingSetting.strengthKey) private var strength = 1.0
  @Environment(\.accent) private var accent
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var sample = false

  private var picked: String? { Accent.normalizeHex(stored) }
  private var shown: Color { ZingSetting.color(stored, scheme: scheme, accent: accent) }

  var body: some View {
    // Its rows come and go on the List's own animation (DESIGN.md, Motion).
    Toggle(isOn: $enabled.animation(Motion.change)) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Sparkle on a tick")
        Text("A sparkle as a supplement is ticked off on Today or Substances.").font(.xs).foregroundStyle(.secondary)
      }
    }
    .accessibilityIdentifier("settings.zing")
    if enabled {
      VStack(alignment: .leading, spacing: 4) {
        Text("Sparkle strength")
        Slider(value: $strength, in: Zing.strengths) { editing in
          if !editing { play() }
        }
        .accessibilityIdentifier("settings.zing.strength")
      }
      LabeledContent {
        HStack(spacing: 12) {
          Text(picked?.uppercased() ?? "Default").font(.xs).monospacedDigit().foregroundStyle(.secondary)
          ColorPicker("Sparkle color", selection: Binding(get: { shown }, set: pick), supportsOpacity: false)
            .labelsHidden()
            .frame(minWidth: 44)
            .accessibilityIdentifier("settings.zing.color")
        }
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text("Sparkle color")
          Text("Default: white in dark mode, the accent color in light mode.").font(.xs).foregroundStyle(.secondary)
        }
      }
      LabeledContent("Try it") {
        Button(action: play) { CheckCircle(on: sample).checkTapArea() }
          .buttonStyle(.borderless)
          .accessibilityLabel("Try the sparkle")
          .accessibilityIdentifier("settings.zing.try")
          // LabeledContent lines "Try it" up with the circle's first text
          // baseline: its bottom while empty, the checkmark's once ticked,
          // so the label hopped on each try. Pinned to the bottom, it stays.
          .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
      }
      if reduceMotion {
        Text("Not shown while Reduce Motion is on in the iPhone's Accessibility settings.").font(.xs).foregroundStyle(.secondary)
      }
      if picked != nil {
        Button("Use default sparkle color") { stored = "" }
          .accessibilityIdentifier("settings.zing.color.default")
      }
    }
  }

  private func pick(_ color: Color) {
    // The picker also reports the colour it opened with: not a choice.
    guard let hex = AppearanceSection.hex(color), hex != AppearanceSection.hex(shown) else { return }
    stored = hex
  }

  /// Ticks the sample circle, then empties it again for the next try.
  private func play() {
    guard !sample else { return }
    Haptic.tap()
    sample = true
    Task {
      try? await Task.sleep(for: .seconds(0.9))
      sample = false
    }
  }
}
