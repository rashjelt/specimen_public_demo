// Insights → How the app works → Sources: the docs list can't drift from
// the app's, and every number that claims research names it.
import Foundation
import Testing

@testable import HealthCore

struct ScienceSourcesTests {
  /// docs/how-the-app-works.md, between its markers, is exactly this list.
  @Test func theDocsListMatches() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../../../../docs/how-the-app-works.md").standardized
    let doc = try String(contentsOf: url, encoding: .utf8)
    let start = try #require(doc.range(of: "<!-- sources:start -->\n"))
    let end = try #require(doc.range(of: "\n<!-- sources:end -->"))
    let found = String(doc[start.upperBound..<end.lowerBound])
    if found != ScienceSources.markdown { print(ScienceSources.markdown) }
    #expect(found == ScienceSources.markdown)
  }

  /// Unique ids, a source for everything but an estimate, links that open.
  @Test func entriesAreComplete() {
    let all = ScienceSources.areas.flatMap(\.sources)
    #expect(Set(all.map(\.id)).count == all.count)
    for s in all {
      #expect(s.kind == .estimate || !s.studies.isEmpty, "\(s.id) has no source")
      for st in s.studies { #expect(st.url.hasPrefix("https://"), "\(st.name)") }
    }
  }
}
