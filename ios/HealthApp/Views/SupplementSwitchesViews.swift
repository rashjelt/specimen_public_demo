// A supplement's two switches (2026-11-21), on its edit card in Substances
// and on an ingredient with Supplement on in Food: Affects sleep, with its
// effect, half-life and late hours (2026-11-25) and how often it was late,
// and Show in Insights. Saved with the item in one transaction, only when
// changed (`changed`).
import HealthCore
import HealthData
import SwiftUI

/// The switches as typed.
struct SupplementSwitchesDraft {
  var affects: Bool
  var positive: Bool
  var halfLife: String
  var hours: String
  var shown: Bool
  /// As the card opened (nil for a new item: the defaults).
  let was: Saved?

  /// What the item has, or would have, saved.
  struct Saved: Equatable {
    var hours: Double?
    var halfLife: Double?
    var positive: Bool
    var shown: Bool
  }

  init(hours: Double?, halfLife: Double?, sleepEffect: String?, inInsights: Bool, saved: Bool) {
    affects = hours != nil
    positive = sleepEffect == LoggedInput.positiveSleepEffect
    self.halfLife = halfLife.map(Format.kg) ?? ""
    // Off until now: the hours start at the default when it's turned on.
    self.hours = Format.kg(hours ?? AffectsSleep.defaultLateHours)
    shown = inInsights
    was = saved ? Saved(hours: hours, halfLife: halfLife, positive: positive, shown: inInsights) : nil
  }

  private var typedHours: (value: Double?, error: String?) { AffectsSleep.typedHours(hours, check: LoggedInput.sleepHoursError) }
  private var typedHalfLife: (value: Double?, error: String?) { AffectsSleep.typedHours(halfLife, check: LoggedInput.halfLifeError) }

  /// What Save sends: off clears the half-life and the effect too, so an
  /// item that doesn't affect sleep carries no settings for it.
  var toSave: Saved {
    affects
      ? Saved(hours: typedHours.value, halfLife: typedHalfLife.value, positive: positive, shown: shown)
      : Saved(hours: nil, halfLife: nil, positive: false, shown: shown)
  }

  var error: String? {
    guard affects else { return nil }
    let h = typedHours
    if let e = h.error { return e }
    if h.value == nil { return "Type the hours before sleep" }
    return typedHalfLife.error
  }

  /// "Late: 45.9 mg or more …", with a half-life and a strength.
  func lateLine(strength: (amount: Double, unit: String)?) -> String? {
    guard affects, error == nil, let strength, strength.amount > 0, let h = typedHours.value, let t = typedHalfLife.value else {
      return nil
    }
    return AffectsSleep.lateLine(strength: strength.amount, unit: strength.unit, hours: h, halfLife: t)
  }

  /// The switches to save with the item, when they differ from what was
  /// saved (a new item: from off and shown); nil leaves them.
  var changed: SupplementSwitchesInput? {
    let next = toSave
    if next == (was ?? Saved(hours: nil, halfLife: nil, positive: false, shown: true)) { return nil }
    return SupplementSwitchesInput(
      affectsSleepHours: next.hours, halfLifeHours: next.halfLife, positive: next.positive, inInsights: next.shown)
  }
}

/// The two switches; Affects sleep's settings while it is on.
struct SupplementSwitchesRows: View {
  @Binding var draft: SupplementSwitchesDraft
  /// One dose's strength, for the Late line (Library items with one).
  var strength: (amount: Double, unit: String)? = nil
  /// The saved item's name, for how often it was late (none for a new item).
  var late: (session: UserSession, name: String)? = nil
  /// Arrives after the card shows (a readout over 60 nights).
  @State private var lateNights: LateNights?
  /// The Effect control on its row's right: room for "Negative" and "Positive".
  private static let effectWidth: CGFloat = 176

  var body: some View {
    // The switch heads its settings (your pick 3a, 2026-11-26): Effect,
    // Late within and Half-life are rows of one kind under it, a hairline
    // between each, and one more before Show in Insights. Every row title
    // is 16 pt regular (your pick B): position says which heads which.
    VStack(alignment: .leading, spacing: 0) {
      // No animation: its settings open inside this row (Motion.appear).
      Toggle(isOn: $draft.affects) {
        Text("Affects sleep").font(.base)
      }
      .frame(minHeight: BoxFieldMetrics.rowHeight)
      if draft.affects {
        VStack(alignment: .leading, spacing: 0) {
          Hairline()
          HStack(spacing: 12) {
            Text("Effect").font(.base)
            Spacer(minLength: 0)
            WebSegmented(selection: $draft.positive, options: [(false, "Negative"), (true, "Positive")], inCard: true)
              .font(.sm.weight(.medium))
              .frame(width: Self.effectWidth)
          }
          .frame(minHeight: BoxFieldMetrics.rowHeight)
          Hairline()
          HoursFieldRow(title: LateWithinText.title, note: LateWithinText.note, text: $draft.hours)
          Hairline()
          HoursFieldRow(title: "Half-life", note: "Optional. With it, doses add up", text: $draft.halfLife)
          VStack(alignment: .leading, spacing: 4) {
            if let e = draft.error {
              Text(e).font(.xs).foregroundStyle(.red)
            } else if let line = draft.lateLine(strength: strength) {
              Text(line).font(.xs).foregroundStyle(.primary.opacity(0.7))
            }
            if let n = lateNights, let line = NightReasons.patternLine(late: n.late, of: n.of) {
              Text(line).font(.xs).foregroundStyle(.primary.opacity(0.7))
            }
          }
          .padding(.top, 8)
        }
        .transition(Motion.appear)
      }
      Hairline()
      Toggle(isOn: $draft.shown) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Show in Insights").font(.base)
          Text("Off: it isn't compared in Insights → Substances and sleep. Its logs and micronutrients stay.")
            .font(.xs)
            .foregroundStyle(.primary.opacity(0.7))
            // On Food's ingredient form the row was cut to one line.
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(minHeight: BoxFieldMetrics.rowHeight)
    }
    .task(id: late?.name) {
      guard let late else { return }
      // The line only informs: a failed read leaves it off and logs (answer 2a).
      let values = late.session.readouts.lateNights(late.name)
      _ = await ReadoutFeed.run(values, name: "lateNights", hadValue: lateNights != nil) { lateNights = $0 }
    }
  }
}
