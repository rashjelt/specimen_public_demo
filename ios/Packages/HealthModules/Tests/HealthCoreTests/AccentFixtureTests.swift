// Step 8a's fixed answers (ios/Fixtures/web-logic.json → accent): hex
// normalising, luminance, contrast, the label colour on the accent, the
// contrast per place and the low-contrast warning.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let accent: A
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private struct A: Decodable {
  struct Normalize: Decodable {
    let input: String?
    let out: String?
  }
  struct Contrast: Decodable { let buttons, light, dark: Double }
  struct Colour: Decodable {
    let hex: String
    let luminance: Double
    let labelOn: String
    let contrast: Contrast
    let warning: String?
  }
  struct Pair: Decodable {
    let a, b: String
    let out: Double
  }
  let normalize: [Normalize]
  let colours: [Colour]
  let pairs: [Pair]
}

private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 1e-9 * max(1, abs(b)) }

@Suite struct AccentFixtureTests {
  fileprivate let accent = File.shared.accent

  @Test func normalizesLikeTheWeb() {
    #expect(accent.normalize.count >= 10)
    for c in accent.normalize { #expect(Accent.normalizeHex(c.input) == c.out, "\(c.input ?? "nil")") }
  }

  @Test func luminanceAndLabelsMatch() {
    #expect(accent.colours.count >= 40)
    for c in accent.colours {
      #expect(close(Accent.luminance(c.hex), c.luminance), "\(c.hex)")
      #expect(Accent.labelOn(c.hex) == c.labelOn, "\(c.hex)")
    }
  }

  @Test func contrastsAndWarningsMatch() {
    for c in accent.colours {
      let mine = Accent.accentContrast(c.hex)
      #expect(close(mine.buttons, c.contrast.buttons), "\(c.hex) buttons")
      #expect(close(mine.light, c.contrast.light), "\(c.hex) light")
      #expect(close(mine.dark, c.contrast.dark), "\(c.hex) dark")
      #expect(Accent.contrastWarning(c.hex) == c.warning, "\(c.hex)")
    }
    #expect(accent.colours.contains { $0.warning != nil } && accent.colours.contains { $0.warning == nil })
  }

  @Test func contrastBetweenColours() {
    for p in accent.pairs { #expect(close(Accent.contrast(p.a, p.b), p.out), "\(p.a) \(p.b)") }
  }

  @Test func theWarningNamesTheMode() {
    #expect(Accent.contrastWarning("#ffee99") == "Low contrast in light mode: some text and marks may be hard to see.")
    #expect(Accent.contrastWarning("#123456") == "Low contrast in dark mode: some text and marks may be hard to see.")
    #expect(Accent.contrastWarning(Accent.defaultLight) == nil)
  }
}
