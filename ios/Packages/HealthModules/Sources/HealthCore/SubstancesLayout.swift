// Substances' Edit mode (Specimen, 2026-11-19): what "+ Add" and × do to a
// supplement's lists, and the order of the screen's sections, which you
// drag in Edit mode and the phone keeps.
import Foundation

extension Routine {
  /// A supplement's placement after "+ Add to `list`" ("am", "pm" or
  /// "asNeeded"): onto that list, kept on the other one.
  public static func adding(_ p: Placement, to list: String, daily: Bool) -> Placement {
    switch list {
    case "am": !daily && (p == .pm || p == .both) ? .both : .am
    case "pm": p == .am || p == .both ? .both : .pm
    default: .asNeeded
    }
  }

  /// A supplement's placement after × on `list`: off that list. Off its
  /// last list it's As needed; off As needed it's No list, still in the
  /// Library (the user's rule: deleting is only there).
  public static func removing(_ p: Placement, from list: String, daily: Bool) -> Placement {
    switch (list, p) {
    case ("am", .both): daily ? .asNeeded : .pm
    case ("am", .am), ("pm", .pm): .asNeeded
    case ("pm", .both): .am
    case ("asNeeded", .asNeeded): Placement.none
    default: p
    }
  }
}

/// The sections of Substances' day screen, in the order you set.
public enum SubstancesLayout {
  /// The loggers first, then what you look up (the user's order,
  /// 2026-12-15). A saved order keeps its own; only an unsaved one follows.
  /// Night out left the page for a sheet that day: a saved "nightOut" is
  /// dropped by `order` as any unknown key.
  public static let defaults = ["am", "pm", "caffeine", "nicotine", "alcohol", "asNeeded", "taken", "schedule"]

  /// The saved order ("am,pm,…"): unknown keys dropped, a key it lacks
  /// (a section added later) at its default place after the one before it.
  public static func order(_ saved: String) -> [String] {
    var out = saved.split(separator: ",").map(String.init).filter { defaults.contains($0) }
    out = out.enumerated().filter { k, x in !out[..<k].contains(x) }.map(\.element)
    for (k, key) in defaults.enumerated() where !out.contains(key) {
      let before = defaults[..<k].last { out.contains($0) }
      out.insert(key, at: before.flatMap { out.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
    }
    return out
  }

  /// `order` with the shown sections dragged (`from`, `to` as SwiftUI's
  /// onMove gives them, counted in `shown`); hidden sections keep their places.
  public static func moved(_ order: [String], shown: [String], from: IndexSet, to: Int) -> [String] {
    let visible = order.filter(shown.contains)
    // SwiftUI's move(fromOffsets:toOffset:), which HealthCore can't import.
    let moving = from.sorted().filter { $0 < visible.count }.map { visible[$0] }
    var rest = visible.enumerated().filter { !from.contains($0.offset) }.map(\.element)
    rest.insert(contentsOf: moving, at: min(rest.count, max(0, to - from.filter { $0 < to }.count)))
    var next = rest.makeIterator()
    return order.map { shown.contains($0) ? next.next()! : $0 }
  }

  public static func text(_ order: [String]) -> String { order.joined(separator: ",") }
}
