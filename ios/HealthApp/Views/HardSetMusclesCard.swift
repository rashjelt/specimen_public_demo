// Settings → Gym → Hard sets per muscle (2026-11-26): a switch per muscle
// for whether it shows in Gym's Hard sets per muscle, a workout's chart
// button and Insights' Training volume; Abs off at first. Kept on this
// phone per database, as Gym frequency, so the screens follow at once; the
// counting itself doesn't change. Logic: `Muscles.hardSetsOff`, `isLastOn`.
import HealthCore
import SwiftUI

/// Where the switched-off muscles are kept: a sorted list per database
/// (the demo has its own; each new demo starts at the default).
enum HardSetMuscles {
  static let prefix = "hardsets.off."
  static func key(_ userId: String) -> String { prefix + userId }

  static func stored(_ userId: String, _ defaults: UserDefaults = .standard) -> Set<String> {
    Muscles.hardSetsOff(saved: defaults.stringArray(forKey: key(userId)))
  }

  static func save(_ off: Set<String>, _ userId: String, _ defaults: UserDefaults = .standard) {
    defaults.set(off.sorted(), forKey: key(userId))
  }
}

/// The card under Gym's first one: a grey title, the 13 muscles in the
/// app's order, the note under it. The last muscle on can't be switched off.
struct HardSetMusclesCard: View {
  let off: Binding<Set<String>>

  var body: some View {
    // Read here, so a change shows at once (kept on this phone, not in the readout).
    let now = off.wrappedValue
    SettingsCard {
      SettingsSubheading("Hard sets per muscle")
      ForEach(Muscles.all, id: \.self) { m in
        Toggle(m, isOn: Binding(get: { !now.contains(m) }, set: { on in
          if on { off.wrappedValue.remove(m) } else { off.wrappedValue.insert(m) }
        }))
        .disabled(Muscles.isLastOn(m, off: now))
        .accessibilityIdentifier("settings.hardSets.\(m)")
      }
    } note: {
      Text("Off: the muscle is left out of Hard sets per muscle and Insights' Training volume. Its sets are still saved.")
    }
  }
}
