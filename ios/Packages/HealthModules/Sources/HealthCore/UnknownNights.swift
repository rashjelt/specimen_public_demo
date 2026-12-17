// The night after a day marked not logged for substances (docs/skip-day-plan.md
// step 2): nothing logged that day says nothing about the night, so the night
// is unknown, never a clean one. It gets no late mark, leaves every normal
// like a marked night and the counts of nights (your answer 10, cautious), and
// is left out of Substances and sleep, Supplements and sleep, the half-life
// fit and Last meal → bed (answer 11a). What was logged on the day stays.
import Foundation

public enum UnknownNights {
  /// "The night after day D" is the sleep keyed by evening food day D, as
  /// `NightSummaries.sleepUnits` keys it: the night out it ended, else the
  /// wake-up day − 1. Each such night is flagged `unknown` and loses its
  /// mark; the rest come back as they were.
  public static func apply(_ nights: [Night], evenings: Set<String>, nightsOut: [NightInfo]) -> [Night] {
    if evenings.isEmpty { return nights }
    let ended = Marks.endedBy(nightsOut, onsets: nights.map { $0.onset.flatMap(parseMs) })
    return nights.enumerated().map { i, n in
      guard evenings.contains(ended[i]?.first?.row.day ?? FoodDay.addDays(n.day, -1)) else { return n }
      var u = n
      u.unknown = true
      u.mark = nil
      return u
    }
  }

  /// The analysis nights whose evening was marked, split off before nights
  /// with and without are counted: the nights kept, and the left-out days.
  public static func split(_ nights: [DoseNight], evenings: Set<String>) -> (known: [DoseNight], leftOut: [String]) {
    if evenings.isEmpty { return (nights, []) }
    var known: [DoseNight] = []
    var leftOut: [String] = []
    for n in nights {
      if evenings.contains(n.day) { leftOut.append(n.day) } else { known.append(n) }
    }
    return (known, leftOut)
  }

  /// How many left-out nights fall on or after `since` (a supplement's
  /// first log, the start of Substances and sleep).
  public static func count(_ leftOut: [String], since: String) -> Int { leftOut.filter { $0 >= since }.count }

  /// How many fall in the period picked on Substances and sleep (`Dose.inPeriod`).
  public static func count(_ leftOut: [String], today: String, days: Int) -> Int {
    let from = FoodDay.addDays(today, -days)
    return leftOut.filter { $0 > from }.count
  }

  /// Substances and sleep's "N nights left out" line: in the period picked
  /// and on or after the nights' start (the first Substances log, or a
  /// supplement's first log), as the analysis counts its own nights.
  public static func count(_ leftOut: [String], today: String, days: Int, since: String) -> Int {
    count(leftOut.filter { $0 >= since }, today: today, days: days)
  }

  /// Recent nights' line for an unknown night (step 4): it has no mark, so
  /// what was logged comes from the night's inputs, as on Today's card;
  /// then why the rest is missing. "Night out, 2 drinks, nicotine 1.
  /// Substances weren't logged this day."
  public static func recentDetail(nightOut: Bool, inputs: NightInputs?) -> String {
    let parts = [
      nightOut ? "Night out" : nil,
      inputs?.alcohol.map { Format.drinksText($0.drinks) },
      inputs?.nicotine.map { "nicotine \(jsString($0.units))" },
      (inputs?.caffeine?.mg ?? 0) > 0 ? "caffeine" : nil,
    ].compactMap { $0 }
    return (parts.isEmpty ? "" : parts.joined(separator: ", ") + ". ") + "Substances weren't logged this day."
  }

  /// The days of the week marked not logged for substances (Monday's review).
  public static func days(_ evenings: Set<String>, from: String, to: String) -> Int {
    evenings.filter { $0 >= from && $0 <= to }.count
  }
}
