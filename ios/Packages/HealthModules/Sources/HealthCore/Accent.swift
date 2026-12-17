// The accent colour (Settings → Appearance).
// Pure: no UI, no database. Colours are "#rrggbb" strings, as stored in
// profile.accent_color.
import Foundation

public enum Accent {
  /// The default accent, one shade per mode (AccentColor in the asset catalogue).
  public static let defaultLight = "#e8590c"
  public static let defaultDark = "#ff6b1a"

  /// The two backgrounds the accent sits on as text.
  public static let backgroundLight = "#f2f2f7"
  public static let backgroundDark = "#000000"

  /// Button labels on the accent: whichever of these reads better.
  public static let labelLight = "#ffffff"
  public static let labelDark = "#111111"

  /// WCAG 2.2: 3:1 for large text and UI parts.
  public static let minContrast = 3.0

  /// "#E8590C", "e8590c" or "#e59" → "#e8590c"; anything else → nil.
  public static func normalizeHex(_ input: String?) -> String? {
    guard var h = input?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
    if h.hasPrefix("#") { h.removeFirst() }
    let hexDigits = Set("0123456789abcdef")
    guard h.allSatisfy({ hexDigits.contains($0) }) else { return nil }
    if h.count == 3 { h = String(h.flatMap { [$0, $0] }) }
    return h.count == 6 ? "#\(h)" : nil
  }

  /// The red, green and blue channels (0–255) of a normalized "#rrggbb".
  public static func rgb(_ hex: String) -> (r: Int, g: Int, b: Int) {
    let n = Int(hex.dropFirst(), radix: 16) ?? 0
    return (n >> 16, (n >> 8) & 255, n & 255)
  }

  private static func channel(_ c: Int) -> Double {
    let s = Double(c) / 255
    return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
  }

  /// WCAG relative luminance of a #rrggbb colour.
  public static func luminance(_ hex: String) -> Double {
    let (r, g, b) = rgb(hex)
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
  }

  /// WCAG contrast ratio between two #rrggbb colours (1–21).
  public static func contrast(_ a: String, _ b: String) -> Double {
    let la = luminance(a), lb = luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
  }

  /// The label colour for text on the accent: white while it reaches
  /// `minContrast`, else whichever contrasts more.
  public static func labelOn(_ accent: String) -> String {
    let white = contrast(accent, labelLight)
    if white >= minContrast { return labelLight }
    return white >= contrast(accent, labelDark) ? labelLight : labelDark
  }

  /// How readable the accent is: labels on buttons, and the accent on each
  /// mode's background.
  public struct Contrast: Equatable, Sendable {
    public let buttons: Double
    public let light: Double
    public let dark: Double
  }

  public static func accentContrast(_ accent: String) -> Contrast {
    Contrast(
      buttons: contrast(accent, labelOn(accent)),
      light: contrast(accent, backgroundLight),
      dark: contrast(accent, backgroundDark))
  }

  /// Which mode the accent is hard to see in, in words; nil when it's fine.
  /// Button labels always pass (`labelOn`), and no colour fails on both
  /// backgrounds, so at most one mode is named.
  public static func contrastWarning(_ accent: String) -> String? {
    let c = accentContrast(accent)
    let mode = c.light < minContrast ? "light mode" : c.dark < minContrast ? "dark mode" : nil
    return mode.map { "Low contrast in \($0): some text and marks may be hard to see." }
  }
}
