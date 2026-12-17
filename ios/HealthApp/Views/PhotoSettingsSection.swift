// Settings → Progress photos (step 8b1): the poses (order, remove,
// add), how often, the day or days, the start week for every 2 weeks, and
// the next photo day. Each change saves at once, like every Settings picker
// on the phone; the checks refuse what the server would, with its text.
// Step 8b2: Reminder (a notification on this phone, PhotoReminder.swift) and
// its time, the settings' reminder time. Show Progress photos (profile
// show_photos, 2026-11-10): off hides them on Body and Today and sets no reminder.
// The demo has no reminder (docs/demo-mode-plan.md).
import HealthCore
import HealthData
import SwiftUI

struct PhotoSettingsSection: View {
  let settings: PhotoSettings
  let actions: SettingsActions
  /// The demo: no reminder (it keeps the real copy's).
  var demo = false
  @State private var notice: String?
  @AppStorage(PhotoReminder.key) private var reminderOn = false

  private static let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

  private var today: String { FoodDay.dayKey(Date()) }
  private var thisWeek: String { FoodDay.weekStart(today) }

  /// Saves the settings with one thing changed.
  private func save(
    poses: [String]? = nil, weekday: Int? = nil, frequency: Photos.Frequency? = nil, second: Int? = nil,
    cycleStart: String?? = nil, time: String? = nil
  ) {
    notice = nil
    let f = frequency ?? settings.frequency
    let w = weekday ?? settings.reminderWeekday
    var s = second ?? settings.secondWeekday
    // Switching to twice a week picks a second day that isn't the first.
    if frequency == .twice && s == w { s = ((w + 2) % 7) + 1 }
    // Every 2 weeks counts from this week's Monday unless a start was chosen.
    var start = cycleStart ?? settings.cycleStart
    if f == .biweekly && start == nil { start = thisWeek }
    do {
      try actions.write {
        try $0.savePhotoSettings(
          poses: poses ?? settings.poses, weekday: w, frequency: f, secondWeekday: s, cycleStart: start, reminderTime: time)
      }
    } catch {
      notice = settingsFailure(error)
    }
  }

  /// The reminder time as a date today (for the time picker), and back.
  private var reminderDate: Binding<Date> {
    Binding {
      let parts = settings.reminderTime.split(separator: ":").compactMap { Int($0) }
      return Calendar.current.date(bySettingHour: parts.first ?? 8, minute: parts.last ?? 0, second: 0, of: Date()) ?? Date()
    } set: { date in
      let c = Calendar.current.dateComponents([.hour, .minute], from: date)
      let time = String(format: "%02d:%02d", c.hour ?? 8, c.minute ?? 0)
      if time != settings.reminderTime { save(time: time) }
    }
  }

  /// Turning it on asks for notifications; refused, it stays off.
  private var reminderSwitch: Binding<Bool> {
    Binding { reminderOn } set: { on in
      notice = nil
      // The Time row comes and goes on the List's own animation (DESIGN.md, Motion).
      guard on else { return withAnimation(Motion.change) { reminderOn = false } }
      Task {
        if await PhotoReminder.allowed() {
          withAnimation(Motion.change) { reminderOn = true }
        } else {
          notice = "Notifications for Specimen are off in the iPhone's Settings."
        }
      }
    }
  }

  private func dayPicker(_ title: String, _ value: Int, id: String, set: @escaping (Int) -> Void) -> some View {
    Picker(title, selection: Binding(get: { value }, set: set)) {
      ForEach(1...7, id: \.self) { Text(Self.days[$0 - 1]).tag($0) }
    }
    .accessibilityIdentifier(id)
  }

  var body: some View {
    let next = Photos.nextPhotoDay(FoodDay.addDays(today, -1), settings.schedule)
    SettingsCard {
      SavedSwitch(
        id: "settings.photos", title: "Show Progress photos", help: "Body, Today's photo day and the reminder.",
        value: settings.shown
      ) { on in try actions.write { try $0.saveShowPhotos(on) } }
      NavigationLink {
        PoseList(poses: settings.poses) { save(poses: $0) }
      } label: {
        LabeledContent("Poses", value: settings.poses.map(Photos.poseLabel).joined(separator: ", "))
          .lineLimit(1)
      }
      Picker("How often", selection: Binding(get: { settings.frequency }, set: { save(frequency: $0) })) {
        ForEach(Photos.Frequency.allCases, id: \.self) { Text($0.label).tag($0) }
      }
      .accessibilityIdentifier("settings.photoFrequency")
      dayPicker(settings.frequency == .twice ? "First day" : "Day", settings.reminderWeekday, id: "settings.photoDay") {
        save(weekday: $0)
      }
      if settings.frequency == .twice {
        dayPicker("Second day", settings.secondWeekday, id: "settings.photoSecondDay") { save(second: $0) }
      }
      if settings.frequency == .biweekly {
        let start = settings.cycleStart ?? thisWeek
        let thisWeekIsPhotoWeek = (abs(WeightTrend.daysBetween(start, thisWeek)) / 7) % 2 == 0
        Picker("Starting", selection: Binding(get: { thisWeekIsPhotoWeek }, set: { save(cycleStart: .some($0 ? thisWeek : FoodDay.addDays(thisWeek, 7))) })) {
          Text("This week").tag(true)
          Text("Next week").tag(false)
        }
        .accessibilityIdentifier("settings.photoStart")
      }
      if !demo {
        Toggle("Reminder notification", isOn: reminderSwitch)
          .accessibilityIdentifier("settings.photoReminder")
        if reminderOn {
          DatePicker("Time", selection: reminderDate, displayedComponents: .hourAndMinute)
            .accessibilityIdentifier("settings.photoReminderTime")
        }
      }
    } note: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Next photo day: \(next == today ? "today" : Format.dayLabel(next)). Keep the place, light and time the same.")
        if reminderOn && !demo { Text("A notification on this iPhone at this time on each photo day, unless the photos are taken.") }
        if let notice { Text(notice).foregroundStyle(.red) }
      }
    }
  }
}

/// The poses in the order the camera goes through them: drag to reorder,
/// swipe to remove (one always stays), add a new one by name.
private struct PoseList: View {
  let poses: [String]
  let save: ([String]) -> Void
  @State private var draft: [String]
  @State private var newPose = ""

  init(poses: [String], save: @escaping ([String]) -> Void) {
    self.poses = poses
    self.save = save
    _draft = State(initialValue: poses)
  }

  private var newKey: String { Photos.poseKey(newPose) }

  var body: some View {
    CardList {
      Section {
        ForEach(draft, id: \.self) { Text(Photos.poseLabel($0)) }
          .onMove { from, to in
            draft.move(fromOffsets: from, toOffset: to)
            save(draft)
          }
          .onDelete { rows in
            guard draft.count > rows.count else { return }
            draft.remove(atOffsets: rows)
            save(draft)
          }
          .deleteDisabled(draft.count == 1)
      }
      Section {
        HStack {
          TextField("Add pose, e.g. Back", text: $newPose)
            .submitLabel(.done)
            .onSubmit(add)
          Button("Add", action: add).disabled(newKey.isEmpty || draft.contains(newKey) || draft.count >= 12)
        }
      }
    }
    .environment(\.editMode, .constant(.active))
    .inlineTitle("Poses")
    .onChange(of: poses) { _, new in draft = new }
  }

  private func add() {
    guard !newKey.isEmpty, !draft.contains(newKey), draft.count < 12 else { return }
    draft.append(newKey)
    newPose = ""
    save(draft)
  }
}
