// What Today's last-night card and the night summary say about a marked
// night (late doses plan 2026-11-25, "The model" rules 4 and 5): the card's
// one line, the items taken during a night out (listed with it, not on the
// card), the names for the summary, and the edit card's line on how often
// an item was late. Alcohol plays no part in the line (its drinks line stays).
// Checked by NightReasonsTests.
import Foundation

public enum NightReasons {
  /// A sleep aid is named on the card only while it was late on under this
  /// share of the 60 recorded nights before (the user's number).
  public static let aidShare = 0.5  // science: decisions.md 2026-11-25

  /// The card's link: a night without a night out has a summary, not a
  /// night out (the card used to say "View night out" after any marked night).
  public static func linkLabel(hadNightOut: Bool) -> String {
    hadNightOut ? "View night out" : "View night summary"
  }

  /// Under `aidShare` of the nights: the card shows it. With no nights
  /// before yet there is no habit to leave out, so it shows.
  public static func isRareAid(lateOn: Int, of nights: Int) -> Bool {
    nights == 0 || Double(lateOn) < Double(nights) * aidShare
  }

  /// A late substance as the card and the summary see it.
  public struct Reason: Sendable, Equatable {
    public enum Kind: Sendable { case stimulant, aid }
    /// `LateDoses.keys`'s key: "caffeine", "nicotine" or "item:" + supplementKey.
    public let key: String
    public let name: String
    public let kind: Kind
  }

  /// The mark's late substances: nicotine, caffeine and the switched items
  /// (all stimulants here), then the sleep aids. Alcohol is not one.
  public static func reasons(_ m: NightMark) -> [Reason] {
    var out: [Reason] = []
    if m.nicotine > 0 { out.append(Reason(key: "nicotine", name: "nicotine", kind: .stimulant)) }
    if m.caffeineLate { out.append(Reason(key: "caffeine", name: "caffeine", kind: .stimulant)) }
    for s in m.substances { out.append(Reason(key: "item:" + NightSummaries.supplementKey(s), name: s, kind: .stimulant)) }
    for s in m.aids { out.append(Reason(key: "item:" + NightSummaries.supplementKey(s), name: s, kind: .aid)) }
    return out
  }

  /// Rule 5: a substance whose latest log before sleep was taken while one
  /// of the unit's nights out was active goes with the night out; the rest
  /// count into the card's line. "Active" is the night out's window as
  /// `NightSummaries.unitLogs` reads it (start to end, both included). A
  /// substance with no known time (a dose from before the waking day) counts.
  public static func split(_ m: NightMark, unit: SleepUnit, lastAt: [String: Double])
    -> (counted: [Reason], nightOut: [Reason])
  {
    let windows = NightSummaries.OutWindows(unit.nightsOut).all
    var counted: [Reason] = []
    var nightOut: [Reason] = []
    for r in reasons(m) {
      let during = lastAt[r.key].map { t in windows.contains { t >= $0.start && t <= $0.end } } ?? false
      if during { nightOut.append(r) } else { counted.append(r) }
    }
    return (counted, nightOut)
  }

  /// The split from a summary's own logs: each substance's latest time.
  public static func split(_ s: NightSummary) -> (counted: [Reason], nightOut: [Reason]) {
    guard let m = s.mark else { return ([], []) }
    return split(m, unit: s.unit, lastAt: lastTimes(s.inputs, onset: s.unit.onset))
  }

  /// The latest log of each substance in the night's inputs (ms), by key.
  static func lastTimes(_ i: NightInputs, onset: Double?) -> [String: Double] {
    var out: [String: Double] = [:]
    for t in i.items { if let ms = parseMs(t.lastAt) { out["item:" + t.key] = ms } }
    if let n = i.nicotine, let ms = parseMs(n.lastAt) { out["nicotine"] = ms }
    if let c = i.caffeine, let onset, let h = c.doses.map(\.hoursBefore).filter({ $0 >= 0 }).min() {
      out["caffeine"] = onset - h * Stats.hourMs
    }
    return out
  }

  /// Rule 4, the card's one line from what counts: stimulants alone, a sleep
  /// aid alone (only one under `aidShare`), or both.
  public static func line(_ counted: [Reason], frequentAids: [String]) -> String? {
    let frequent = Set(frequentAids.map { "item:" + $0 })
    let stimulants = counted.filter { $0.kind == .stimulant }.count
    let aid = counted.contains { $0.kind == .aid && !frequent.contains($0.key) }
    switch (stimulants, aid) {
    case (0, false): return nil
    case (0, true): return "Sleep aid taken"
    case (_, true): return "Sleep may be affected"
    case (1, false): return "Stimulant taken late"
    default: return "Stimulants taken late"
    }
  }

  /// The card's line for a summary.
  public static func line(_ s: NightSummary) -> String? {
    if s.substancesNotLogged { return nil }
    return s.mark.flatMap { line(split(s).counted, frequentAids: $0.frequentAids) }
  }

  /// Today's card (and Recent nights) show a night with a line, drinks or a
  /// night out, never the link alone. Without a night out nothing is split off.
  /// A night after a day marked not logged for substances has no mark, so
  /// it shows only with a night out, whose line then says it wasn't logged
  /// (decisions.md 2026-12-15; it showed by itself before).
  public static func shows(_ unit: SleepUnit) -> Bool {
    if !unit.nightsOut.isEmpty { return true }
    guard let m = unit.sleep?.mark else { return false }
    return m.alcoholG >= Marks.alcoholG || line(reasons(m), frequentAids: m.frequentAids) != nil
  }

  /// The night summary's names: what marked the night (alcohol, then the
  /// substances above) and what was taken during the night out.
  public static func names(_ s: NightSummary) -> (marked: String?, nightOut: String?) {
    guard let m = s.mark else { return (nil, nil) }
    let parts = split(s)
    let marked = (m.alcoholG >= Marks.alcoholG ? ["alcohol (\(Format.drinksText(m.drinks)))"] : []) + parts.counted.map(\.name)
    return (marked.isEmpty ? nil : listText(marked), parts.nightOut.isEmpty ? nil : listText(parts.nightOut.map(\.name)))
  }

  /// The night summary lists a supplement or medicine only when its Affects
  /// sleep is on (the user's rule, 2026-11-25: creatine says nothing about
  /// the night). `affectsSleep` holds supplementKeys
  /// (`SupplementSwitches.sleepHours`). The export keeps every dose.
  public static func listed(_ items: [TakenSupplement], affectsSleep: Set<String>) -> [TakenSupplement] {
    items.filter { affectsSleep.contains($0.key) }
  }

  /// The same for a name in the night's Logged list.
  public static func isListed(_ name: String, affectsSleep: Set<String>) -> Bool {
    affectsSleep.contains(NightSummaries.supplementKey(name))
  }

  /// "a", "a and b", "a, b and c".
  static func listText(_ xs: [String]) -> String {
    xs.count <= 1 ? (xs.first ?? "") : "\(xs.dropLast().joined(separator: ", ")) and \(xs.last!)"
  }

  // MARK: The edit card

  /// How many of the last 60 nights with recorded sleep an item was late on
  /// (its marks), and how many such nights there are (fewer at first). An
  /// unknown night (`UnknownNights`) is in neither number.
  public static func lateNights(_ name: String, _ nights: [Night]) -> (late: Int, of: Int) {
    let key = NightSummaries.supplementKey(name)
    let last = nights.filter(Readiness.slept).sorted { $0.day < $1.day }.suffix(LateDoses.patternNights).filter { !$0.unknown }
    let late = last.filter { n in
      n.mark.map { ($0.substances + $0.aids).contains { NightSummaries.supplementKey($0) == key } } ?? false
    }.count
    return (late, last.count)
  }

  /// The edit card's last line: late on more than 1 in 4 of the nights is
  /// the user's pattern (rule 6), so those nights stay in the normals. None
  /// without nights or without a late one.
  public static func patternLine(late: Int, of nights: Int) -> String? {
    guard nights > 0, late > 0 else { return nil }
    let head = "Late on \(late) of your last \(nights) night\(nights == 1 ? "" : "s")"
    return Double(late) > Double(nights) * Marks.frequentShare
      ? "\(head): that is your normal, so those nights stay in."
      : "\(head): those nights are left out of your normals."
  }
}
