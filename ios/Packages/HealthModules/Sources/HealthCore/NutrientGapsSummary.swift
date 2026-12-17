// Micronutrient intake shown by exception (16a, UI patterns step 4B,
// 2026-11-24): the rows that need attention, the met ones folded into one
// opener. No answer line over them since 2026-11-27: the rows say it.

/// The card's rows sorted for showing by exception.
public struct NutrientGapsSummary: Sendable, Equatable {
  /// Clear gaps, then under the target, then without enough data, then
  /// above the upper level; each in the order given.
  public let attention: [NutrientGap]
  /// Met, and not above the upper level.
  public let met: [NutrientGap]

  /// The fold's title: "19 targets met".
  public var metTitle: String { "\(met.count) target\(met.count == 1 ? "" : "s") met" }
}

extension NutrientGaps {
  private enum Place: Int { case gap, under, noData, above, met }

  /// Each row in one place, as its status reads on the card: above the
  /// upper level first, then a clear gap, under the target, not enough data.
  private static func place(_ g: NutrientGap) -> Place {
    if g.aboveUpper != nil { return .above }
    if isClearGap(g) { return .gap }
    switch g.status {
    case .below: return .under
    case .unknown: return .noData
    // Over a limit is a clear gap (`isClearGap`), so only met is left.
    case .met, .over: return .met
    }
  }

  public static func summary(_ gaps: [NutrientGap]) -> NutrientGapsSummary {
    var by: [Place: [NutrientGap]] = [:]
    for g in gaps { by[place(g), default: []].append(g) }
    return NutrientGapsSummary(
      attention: [Place.gap, .under, .noData, .above].flatMap { by[$0] ?? [] }, met: by[.met] ?? [])
  }
}
