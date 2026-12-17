// How the phone's database stores times and JSON, and the error a refused
// value throws. Shared by every area's writes.
import Foundation
import HealthCore

/// A value refused before it's saved: the message the screen shows.
public struct InputError: Error, CustomStringConvertible {
  public let description: String
}

enum Stored {
  /// "2026-11-22T10:32:05.123Z".
  static func iso(_ d: Date) -> String {
    d.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
  }

  /// With or without a fraction (the server's "+00:00" times have none).
  static func date(_ s: String?) -> Date? {
    s.flatMap(Timestamp.parse)
  }

  /// JSON with numbers in their shortest form (80.4; JSONSerialization
  /// would write 80.400000000000006) and sorted keys, as the JSON columns
  /// hold it.
  static func json<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(value), as: UTF8.self)
  }
}
