// The backup key as a code a person can write down (docs/local-first-plan.md
// step 2): its 32 bytes in Crockford's base 32 (no I, L, O or U, so nothing
// reads as another letter), 52 characters shown in groups of 4. Reading
// forgives case, spaces, dashes and the look-alikes I, L (1) and O (0).
import Foundation

public enum RecoveryCode {
  static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
  /// 256 bits in 5-bit characters: 52, the last one carrying 1 bit and 4 zeros.
  public static let length = 52
  public static let keyBytes = 32

  /// The code for a 32-byte key, in groups of 4 separated by spaces.
  public static func code(_ key: [UInt8]) -> String {
    precondition(key.count == keyBytes, "a backup key is 32 bytes")
    var chars: [Character] = []
    var buffer: UInt32 = 0
    var bits = 0
    for byte in key {
      buffer = (buffer << 8) | UInt32(byte)
      bits += 8
      while bits >= 5 {
        bits -= 5
        chars.append(alphabet[Int((buffer >> UInt32(bits)) & 31)])
      }
    }
    if bits > 0 { chars.append(alphabet[Int((buffer << UInt32(5 - bits)) & 31)]) }
    return groups(String(chars)).joined(separator: " ")
  }

  /// The groups of 4 a code is shown in.
  public static func groups(_ code: String) -> [String] {
    let chars = Array(code.filter { $0 != " " })
    return stride(from: 0, to: chars.count, by: 4).map { String(chars[$0..<min($0 + 4, chars.count)]) }
  }

  /// The key a typed code stands for; nil when it isn't a whole code.
  public static func key(_ typed: String) -> [UInt8]? {
    var values: [UInt32] = []
    for c in typed.uppercased() {
      if c == " " || c == "-" || c.isNewline { continue }
      let normal: Character =
        switch c {
        case "I", "L": "1"
        case "O": "0"
        default: c
        }
      guard let i = alphabet.firstIndex(of: normal) else { return nil }
      values.append(UInt32(i))
    }
    guard values.count == length else { return nil }
    var out: [UInt8] = []
    var buffer: UInt32 = 0
    var bits = 0
    for v in values {
      buffer = (buffer << 5) | v
      bits += 5
      if bits >= 8 {
        bits -= 8
        out.append(UInt8((buffer >> UInt32(bits)) & 0xff))
      }
    }
    // The 4 bits left over must be zero, or the code was mistyped.
    guard out.count == keyBytes, buffer & ((1 << UInt32(bits)) - 1) == 0 else { return nil }
    return out
  }
}
