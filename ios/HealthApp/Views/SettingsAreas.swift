// Settings → Profile, Today, Gym, Food and Body: each group's card on its
// own screen (own screens step 2, 2026-11-25; moved from SettingsView.swift,
// which had grown past 600 lines). Substances, Progress photos and the
// devices have files of their own; App appearance stays in SettingsView.swift.
import HealthCore
import HealthData
import SwiftUI

// MARK: - Profile

/// Settings → Profile: biological sex assigned at birth, birth date, height, Save profile.
struct ProfileSection: View {
  let profile: SettingsHome.Profile
  let actions: SettingsActions
  @State private var sex: String
  @State private var birth: Date?
  @State private var height: String
  @State private var notice: Notice?

  init(profile: SettingsHome.Profile, actions: SettingsActions) {
    self.profile = profile
    self.actions = actions
    _sex = State(initialValue: profile.sex ?? "")
    _birth = State(initialValue: profile.birthDate.flatMap(BirthDay.date))
    _height = State(initialValue: Self.heightText(profile.heightCm))
  }

  /// 172.5 → "172,5", 180 → "180" (a decimal comma, no trailing zero).
  static func heightText(_ cm: Double?) -> String {
    guard let cm else { return "" }
    let text = cm == cm.rounded(.towardZero) ? String(Int(cm)) : String(cm)
    return text.replacingOccurrences(of: ".", with: ",")
  }

  var body: some View {
    SettingsCard {
      Picker("Biological sex assigned at birth", selection: $sex) {
        // Only while nothing is stored: a saved choice isn't cleared back to Not set.
        if profile.sex == nil { Text("Not set").tag("") }
        Text("Female").tag("female")
        Text("Male").tag("male")
        Text("Intersex").tag("intersex")
        Text("Prefer not to say").tag("unspecified")
      }
      .accessibilityIdentifier("settings.sex")
      if let birth {
        DatePicker(
          "Birth date", selection: Binding(get: { birth }, set: { self.birth = $0 }), in: ...Date(),
          displayedComponents: .date
        )
        .environment(\.calendar, BirthDay.calendar)
        .accessibilityIdentifier("settings.birth")
        Button("Clear birth date") { withAnimation(Motion.change) { self.birth = nil } }
          .accessibilityIdentifier("settings.birth.clear")
      } else {
        LabeledContent("Birth date") {
          Button("Set") { withAnimation(Motion.change) { birth = BirthDay.suggested() } }
            .accessibilityIdentifier("settings.birth.set")
        }
      }
      LabeledContent("Height") {
        HStack(spacing: 4) {
          TextField("180", text: $height)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .frame(width: 80)
            .accessibilityIdentifier("settings.height")
          Text("cm").foregroundStyle(.secondary)
        }
      }
      Button("Save profile", action: save)
        .buttonStyle(.accentFillInCard)
        .accessibilityIdentifier("settings.profile.save")
    } note: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Used for your Nordic Nutrition Recommendations values, to estimate resting calories when no device has recorded them, and for the night's blood alcohol estimate. Intersex and Prefer not to say use values midway between female and male.")
        if let notice {
          Text(notice.text).foregroundStyle(notice.failed ? Color.red : Color.secondary)
        }
      }
    }
    .onChange(of: profile) { old, new in
      // The server's or another screen's change; typed-in edits that match are kept.
      if old.sex != new.sex { sex = new.sex ?? "" }
      if old.birthDate != new.birthDate { birth = new.birthDate.flatMap(BirthDay.date) }
      if old.heightCm != new.heightCm { height = Self.heightText(new.heightCm) }
    }
  }

  private func save() {
    notice = nil
    let typed = height.trimmingCharacters(in: .whitespacesAndNewlines)
    var cm: Double?
    if !typed.isEmpty {
      guard let parsed = Format.parseDecimal(typed) else {
        notice = Notice(text: "Height must be 100–250 cm", failed: true)
        return
      }
      cm = parsed
    }
    do {
      let sex = sex.isEmpty ? nil : sex
      let day = birth.map(BirthDay.string)
      try actions.write { try $0.saveProfile(sex: sex, birthDate: day, heightCm: cm) }
      notice = Notice(text: "Saved ✓")
    } catch {
      notice = Notice(text: settingsFailure(error), failed: true)
    }
  }
}

/// A birth date is a calendar day: "YYYY-MM-DD" in the Gregorian calendar,
/// shown by a DatePicker in the same calendar and time zone, so it never shifts.
enum BirthDay {
  static let calendar = Calendar(identifier: .gregorian)

  static func date(_ day: String) -> Date? {
    let p = day.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
  }

  static func string(_ date: Date) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
  }

  /// Where the picker starts when there is no birth date: 30 years ago.
  static func suggested(now: Date = Date()) -> Date {
    calendar.date(byAdding: .year, value: -30, to: now) ?? now
  }
}

// MARK: - Today → Last week review

/// Today's Monday card on or off (the user's ask, 2026-12-08), kept on this
/// phone per database (UserDefaults), as the gym frequency: no server column.
enum WeeklyReviewSetting {
  static let prefix = "today.weeklyReview."
  static func key(_ userId: String) -> String { prefix + userId }

  /// On until it's turned off.
  static func stored(_ userId: String, _ defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: key(userId)) as? Bool ?? true
  }
}

/// Settings → Today's first card: the switch, its title and grey line as
/// Food's switches. Insights keeps its own Last week review either way.
struct WeeklyReviewSwitch: View {
  @Binding var on: Bool

  var body: some View {
    SettingsCard {
      // Kept on this phone, so the save can't fail.
      SavedSwitch(
        id: "settings.weeklyReview", title: "Last week review",
        help: "On Mondays, at the bottom of Today. Insights always has it.", value: on
      ) { on = $0 }
    }
  }
}

// MARK: - Today → Supplement reminders

/// When Today shows the AM and PM lists, or not at all. The lists themselves
/// are edited on Substances.
struct TodayListsSection: View {
  let lists: SettingsHome.TodayLists
  let actions: SettingsActions
  @State private var amOn: Bool
  @State private var pmOn: Bool
  @State private var amUntil: Int
  @State private var pmFrom: Int
  @State private var notice: Notice?

  init(lists: SettingsHome.TodayLists, actions: SettingsActions) {
    self.lists = lists
    self.actions = actions
    _amOn = State(initialValue: lists.amUntil != nil)
    _pmOn = State(initialValue: lists.pmFrom != nil)
    _amUntil = State(initialValue: lists.amUntilSaved)
    _pmFrom = State(initialValue: lists.pmFromSaved)
  }

  /// Half hours from 05:00 to `max` (minutes since midnight).
  private static func halfHours(_ max: Int) -> [Int] { Array(stride(from: 300, through: max, by: 30)) }
  private static let amTimes = halfHours(1440)
  private static let pmTimes = halfHours(1410)

  private struct Draft: Equatable {
    var amOn: Bool
    var pmOn: Bool
    var amUntil: Int
    var pmFrom: Int
  }

  private var draft: Draft { Draft(amOn: amOn, pmOn: pmOn, amUntil: amUntil, pmFrom: pmFrom) }

  private func apply(_ next: Draft) {
    let before = draft
    amOn = next.amOn
    pmOn = next.pmOn
    amUntil = next.amUntil
    pmFrom = next.pmFrom
    notice = nil
    do {
      try actions.write {
        try $0.saveTodayLists(amUntil: next.amOn ? next.amUntil : nil, pmFrom: next.pmOn ? next.pmFrom : nil)
      }
    } catch {
      amOn = before.amOn
      pmOn = before.pmOn
      amUntil = before.amUntil
      pmFrom = before.pmFrom
      notice = Notice(text: settingsFailure(error), failed: true)
    }
  }

  private func set<T>(_ path: WritableKeyPath<Draft, T>, _ value: T) -> Void {
    var next = draft
    next[keyPath: path] = value
    apply(next)
  }

  private func clock(_ m: Int) -> String { m == 1440 ? "24:00" : Format.minutesClock(Double(m)) }

  var body: some View {
    SettingsCard {
      SettingsSubheading("Supplement reminders")
      Toggle("AM list", isOn: Binding(get: { amOn }, set: { set(\.amOn, $0) }))
        .accessibilityIdentifier("settings.am")
      Picker("From \(clock(FoodDay.rolloverHours * 60)) until", selection: Binding(get: { amUntil }, set: { set(\.amUntil, $0) })) {
        ForEach(Self.amTimes, id: \.self) { Text(clock($0)).tag($0) }
      }
      .disabled(!amOn)
      .accessibilityIdentifier("settings.amUntil")
      Toggle("PM list (until sleep)", isOn: Binding(get: { pmOn }, set: { set(\.pmOn, $0) }))
        .accessibilityIdentifier("settings.pm")
      Picker("From", selection: Binding(get: { pmFrom }, set: { set(\.pmFrom, $0) })) {
        ForEach(Self.pmTimes, id: \.self) { Text(clock($0)).tag($0) }
      }
      .disabled(!pmOn)
      .accessibilityIdentifier("settings.pmFrom")
    } note: {
      VStack(alignment: .leading, spacing: 4) {
        Text("When the AM and PM supplement lists show at the top of Today. They always stay on Substances.")
        if amOn && pmOn && pmFrom < amUntil {
          Text("The times overlap: PM shows from \(Format.minutesClock(Double(pmFrom))).")
        }
        if let notice { Text(notice.text).foregroundStyle(notice.failed ? Color.red : Color.secondary) }
      }
    }
    .onChange(of: lists) { _, new in
      amOn = new.amUntil != nil
      pmOn = new.pmFrom != nil
      amUntil = new.amUntilSaved
      pmFrom = new.pmFromSaved
    }
  }
}

// MARK: - Gym, Food, Body

/// Settings → Gym: its card, then the muscles in Hard sets per muscle.
struct GymCard: View {
  let profile: SettingsHome.Profile
  let actions: SettingsActions

  @ViewBuilder var body: some View {
    SettingsCard {
      // Read here, so a change shows at once (kept on this phone, not in the readout).
      let frequency = actions.gymFrequency.wrappedValue
      Picker("Gym frequency", selection: Binding(get: { frequency }, set: { actions.gymFrequency.wrappedValue = $0 })) {
        ForEach(Today.gymFrequencies, id: \.self) { Text("\($0) a week").tag($0) }
      }
      .accessibilityIdentifier("settings.gymFrequency")
      // Saved the other way round (rest_after_last_set), shown as the user worded it.
      SavedSwitch(
        id: "settings.rest", title: "Don't start the rest timer after an exercise's last set",
        help: "On: the timer starts only between sets of the same exercise.", value: !profile.restAfterLastSet
      ) { on in try actions.write { try $0.saveRestAfterLastSet(!on) } }
      SavedSwitch(
        id: "settings.rir", title: "Show RIR", help: "Off: strength estimates assume 2 reps in reserve on every working set.",
        value: profile.showRir
      ) { on in try actions.write { try $0.saveShowRir(on) } }
    }
    HardSetMusclesCard(off: actions.hardSetsOff)
  }
}

/// Settings → Food.
struct FoodCard: View {
  let profile: SettingsHome.Profile
  let actions: SettingsActions
  @Environment(\.accent) private var accent

  var body: some View {
    SettingsCard {
      SavedSwitch(
        id: "settings.micros", title: "Mark foods without micronutrients",
        help: Text("Marks ingredients and meals with ") + Text("µ?").fontWeight(.semibold).foregroundStyle(accent)
          + Text(" when their labels have no vitamins or minerals."),
        value: profile.showMicrosMissing
      ) { on in try actions.write { try $0.saveMicrosMarker(on) } }
      FoodSettingSwitch(
        key: FoodSettings.ingredientCount, on: true, id: "settings.ingredientCount", title: "Show the ingredient count",
        help: "Shows how many of the day's ingredients have micronutrients beside Micronutrients, such as 7/7 ingredients.")
      FoodSettingSwitch(
        key: FoodSettings.reviewFill, on: false, id: "settings.foodReview", title: "Review food table values before adding",
        help: "On: values from food tables go to the paste box first.")
      FoodSettingSwitch(
        key: FoodSettings.reviewBarcode, on: false, id: "settings.barcodeReview", title: "Review barcode values before adding",
        help: "On: values from Open Food Facts go to the paste box first.")
      FoodSettingSwitch(
        key: FoodSettings.showSources, on: true, id: "settings.foodSources", title: "Show each value's source",
        help: "Such as Fineli or Open Food Facts.")
    } note: {
      // Barcodes only: the food tables credit theirs in their own sheet.
      Text("Barcode data: Open Food Facts (Open Database License).")
    }
  }
}

/// Settings → Body.
struct BodyCard: View {
  let profile: SettingsHome.Profile
  let actions: SettingsActions

  var body: some View {
    SettingsCard {
      SavedSwitch(
        id: "settings.bloodPressure", title: "Track blood pressure", help: "Log readings on the Body tab.",
        value: profile.showBloodPressure
      ) { on in try actions.write { try $0.saveShowBloodPressure(on) } }
    }
  }
}
