// A product fetched from Open Food Facts (Food plan step 3, barcode,
// 2026-11-13): one GET per scan, no retry loop (they allow 15 product reads
// a minute), only the fields the form uses, a User-Agent with the app's
// name and version and a contact (read from the build, never the user's
// own address). The answer is read by HealthCore (OpenFoodFacts.read).
import Foundation
import HealthCore

public enum OpenFoodFactsFetch {
  /// "Couldn't reach Open Food Facts.": no network, a timeout, a server error.
  public struct Unreachable: Error {}

  /// The product, nil when Open Food Facts doesn't have it.
  public static func product(_ code: String, userAgent: String, session: URLSession = .shared) async throws -> OFFProduct? {
    guard let url = OpenFoodFacts.url(code) else { return nil }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let (data, response): (Data, URLResponse)
    do {
      (data, response) = try await session.data(for: request)
    } catch {
      throw Unreachable()
    }
    do {
      return try OpenFoodFacts.read(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
    } catch {
      throw Unreachable()
    }
  }

  // MARK: Fetched at the moment of the scan (the barcode audit, 2026-11-16)

  /// The request a meal's scan started before the form opened: one, by
  /// its code, taken by the form's first look-up; a newer scan replaces it.
  @MainActor private static var started: (code: String, task: Task<OFFProduct?, Error>)?

  /// Starts the fetch now, for the form that opens next to take over.
  @MainActor public static func start(_ code: String, userAgent: String) {
    started = (code, Task { try await product(code, userAgent: userAgent) })
  }

  /// The request already under way for this code, if any (taken once, so
  /// it is never answered twice and a failure is never kept: Try again
  /// fetches anew); otherwise a new fetch. Still one request per scan.
  @MainActor public static func lookUp(_ code: String, userAgent: String) async throws -> OFFProduct? {
    if let s = started, s.code == code {
      started = nil
      return try await s.task.value
    }
    return try await product(code, userAgent: userAgent)
  }
}
