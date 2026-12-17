// The phone settles nights out itself (web removal plan step 2): after
// each Oura pull, a recent night whose resolved end (NightsOut.resolve)
// differs from the stored end is settled with that end and source, as the
// old server did after each Oura sync. The same rule (fixture-tested) and
// the same inputs (Oura's sleep onsets, the logs), so the food days
// follow the night once the sleep arrives or 3 h pass.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// Settles each night out started in the last 48 h whose resolved end
  /// moved. Returns how many it settled; a second run settles none, since
  /// the stored end is then the resolved one.
  @discardableResult
  public func settleRecentNights(now: Date = Date()) throws -> Int {
    let since = epochMs(now) - Readouts.recentNightMs
    return try writer.write { db in
      var settled = 0
      for n in try Readouts.nightsOut(db, now: now, startedSince: since) {
        guard let end = n.end, let endMs = parseMs(end.at) else { continue }  // still on
        if let stored = n.row.endAt.flatMap(parseMs), stored == endMs, n.row.endSource == end.source { continue }
        try Self.settleNight(db, id: n.row.id, endAt: endMs, source: end.source, boundary: NightsOut.boundary(n.row.day))
        settled += 1
      }
      return settled
    }
  }
}
