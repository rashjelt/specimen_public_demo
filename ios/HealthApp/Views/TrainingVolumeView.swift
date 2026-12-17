// Insights → Train → Training volume (2026-11-16): which muscles get under
// 10 hard sets a week, 10–20, or over 20, on the last 30 days' average
// (Train's Month numbers). Logic: `Muscles.volume` (HealthCore). The
// muscles switched off in Settings → Gym are left out (2026-11-26).
import HealthCore
import SwiftUI

struct TrainingVolumeView: View {
  let volume: TrainingVolume
  let off: Set<String>
  @State private var workedOpen = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      // Empty only with no set at all: sets for switched-off muscles alone show the rest at 0.
      InfoLine(open: $workedOpen) {
        Text(volume.isEmpty ? "No hard sets logged in the last 30 days." : "Hard sets a week, last 30 days")
          .font(.sm).foregroundStyle(.secondary)
      }
      if !volume.isEmpty {
        let shown = volume.leavingOut(off)
        let low = Format.num(Muscles.hardSetBand.low, 0), high = Format.num(Muscles.hardSetBand.high, 0)
        lines("Under \(low) a week", shown.under, low: true)
        lines("\(low)–\(high) a week", shown.onTrack)
        lines("Over \(high) a week", shown.over)
      }
    }
    // The method behind the ⓘ (less text, 2026-11-27).
    .workedOutSheet(open: $workedOpen) {
      // Not the weekly average over 30 days: the card's first line says it.
      HowPoints(items: [
        "A set counts 1 for each muscle an exercise trains fully and a share for each it works indirectly: ½, or ¾ where studies point that way, and ¼ for forearms, which only grip the bar (an estimate).",
        "If an exercise works a muscle more or less for you, change its share on the exercise's page (Gym → Your exercises, then the exercise) or in a template's editor.",
        "Under about 10 hard sets a week, muscles grew less in studies (Schoenfeld 2017).",
        "Over 20 they still grew more, by less per set, and strength gains level off sooner (Pelland 2026), so no weekly set count marks a muscle as overtrained. Too much shows as falling strength or HRV, which the Deload check watches.",
      ])
    }
  }

  @ViewBuilder private func lines(_ title: String, _ list: [TrainingVolume.Line], low: Bool = false) -> some View {
    if !list.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.sm.weight(.semibold))
        ForEach(list, id: \.muscle) { l in
          HStack {
            Text(l.muscle)
            Spacer()
            // Under 10 in the accent, as Train's bars are.
            Text(Muscles.setsText(l.sets)).monospacedDigit().foregroundStyle(low ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
          }
          .font(.sm)
        }
      }
    }
  }
}
