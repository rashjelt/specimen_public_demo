// Settings' writes: each sets only its own columns of the profile row (made
// with the defaults by the first change), so one setting never overwrites
// another; the profile_history triggers keep a row for every change.
// saveSupplementDaily also moves the PM list's items. The checks throw
// `InputError` before anything is saved, so the screen can show them.
import Foundation
import GRDB
import HealthCore

// MARK: - Checks

enum SettingsChecks {
  /// One of the four stored values (profile_sex_check) or nil; anything else is refused.
  static func sex(_ s: String?) throws {
    if let s, Sex(rawValue: s) == nil { throw InputError(description: "Bad sex value") }
  }

  /// A real calendar day, "YYYY-MM-DD".
  static func birthDate(_ s: String?) throws {
    guard let s else { return }
    let parts = s.split(separator: "-", omittingEmptySubsequences: false)
    guard s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil, parts.count == 3,
      let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]), (1...12).contains(m)
    else { throw InputError(description: "Bad birth date") }
    let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
    let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1]
    guard (1...days).contains(d) else { throw InputError(description: "Bad birth date") }
  }

  static func height(_ h: Double?) throws {
    if let h, !(h >= 100 && h <= 250) { throw InputError(description: "Height must be 100–250 cm") }
  }

  /// Your own caffeine half-life: 1–24 h (profile's check); kept as typed.
  static func ownHalfLife(_ h: Double?) throws {
    if let h, !HalfLifeSource.ownRange.contains(h) {
      throw InputError(description: "Half-life must be 1–24 h")
    }
  }

  /// Whole half hours from 05:00 to `max` minutes since midnight.
  static func halfHour(_ x: Int?, max: Int, _ what: String) throws {
    guard let x else { return }
    if x % 30 != 0 || x < 300 || x > max { throw InputError(description: "Bad \(what) time") }
  }
}

// MARK: - Local writes

extension LocalDatabase {
  typealias ProfileColumns = [(String, DatabaseValueConvertible?)]

  /// The profile row's values before its first change: the database's
  /// defaults.
  static var profileDefaults: ProfileColumns {
    [
    ("sex", nil), ("birth_date", nil), ("height_cm", nil), ("show_micros_missing", false), ("caffeine_half_life_h", nil),
    ("caffeine_half_life_at", nil), ("rest_after_last_set", false), ("today_am", true), ("today_am_until", 840),
    ("today_pm", true), ("today_pm_from", 1080), ("show_caffeine", true), ("show_nicotine", true), ("show_night_out", true),
    ("supplement_daily", false), ("accent_color", nil), ("alcohol_on_substances", false), ("show_rir", false),
    ("show_supplements", true), ("show_photos", true),
    ]
  }

  /// Sets `columns` (and updated_at) on the profile row, made with the
  /// defaults when there is none yet: one insert or one update, so the
  /// history keeps one row per change. `also` runs in the same transaction.
  private func settingsWrite(_ columns: ProfileColumns, now: Date, also: ((Database, String) throws -> Void)? = nil) throws {
    let userId = userId
    try writer.write { db in
      let stamp = Stored.iso(now)
      let set = columns + [("updated_at", stamp)]
      let named = Set(set.map(\.0))
      let insert = [("user_id", userId as DatabaseValueConvertible?)] + Self.profileDefaults.filter { !named.contains($0.0) } + set
        + [("change_xid", 0)]
      try db.execute(
        sql: """
          INSERT INTO profile (\(insert.map(\.0).joined(separator: ", "))) VALUES (\(insert.map { _ in "?" }.joined(separator: ", ")))
          ON CONFLICT (user_id) DO UPDATE SET \(set.map { "\($0.0) = excluded.\($0.0)" }.joined(separator: ", "))
          """, arguments: StatementArguments(insert.map(\.1)))
      try also?(db, stamp)
    }
  }

  /// Settings → Profile: biological sex assigned at birth, birth date, height (the µ?
  /// marker is saved by its own switch).
  public func saveProfile(sex: String?, birthDate: String?, heightCm: Double?, now: Date = Date()) throws {
    try SettingsChecks.sex(sex)
    try SettingsChecks.birthDate(birthDate)
    try SettingsChecks.height(heightCm)
    // Kept as typed (docs/audit-save-failures-plan.md step 3).
    try settingsWrite([("sex", sex), ("birth_date", birthDate), ("height_cm", heightCm)], now: now)
  }

  /// Settings → Gym: rest timer after an exercise's last set too.
  public func saveRestAfterLastSet(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite([("rest_after_last_set", on)], now: now)
  }

  /// Settings → Gym → Show RIR: off hides the RIR column in a workout and
  /// ✓ fills none; logged RIR stays.
  public func saveShowRir(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite([("show_rir", on)], now: now)
  }

  /// Settings → Progress photos → Show Progress photos: off hides them on
  /// Body and Today and stops the reminder; the photos stay.
  public func saveShowPhotos(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite([("show_photos", on)], now: now)
  }

  /// Settings → Substances → Caffeine-free night (batch D).
  public func saveCaffeineFreeLevel(_ level: CaffeineLevel, now: Date = Date()) throws {
    try settingsWrite([("caffeine_free_level", level.rawValue)], now: now)
  }

  /// Settings → Substances → Caffeine half-life: from your nights, the 4 h
  /// average, or your own number (`ownH`, required for "own", kept exactly;
  /// nil leaves the saved one as it is).
  public func saveCaffeineHalfLife(_ source: HalfLifeSource, ownH: Double? = nil, now: Date = Date()) throws {
    try SettingsChecks.ownHalfLife(ownH)
    if source == .own, ownH == nil { throw InputError(description: "Type your half-life in hours") }
    try settingsWrite(
      [("caffeine_half_life_source", source.rawValue)] + (ownH.map { [("caffeine_half_life_own_h", $0)] } ?? []), now: now)
  }

  /// The half-life Insights fitted from your nights, kept on the profile when
  /// it changed; false when nothing was saved.
  @discardableResult
  public func keepCaffeineHalfLife(_ h: Double, now: Date = Date()) throws -> Bool {
    let saved = try writer.read { db in try Row.fetchOne(db, sql: "SELECT caffeine_half_life_h FROM profile LIMIT 1") }
    if let saved, let old = Readouts.num(saved, "caffeine_half_life_h"), old == h { return false }
    try settingsWrite([("caffeine_half_life_h", h), ("caffeine_half_life_at", Stored.iso(now))], now: now)
    return true
  }

  /// Settings → Body → Show Blood pressure (off by default): off hides the
  /// Blood pressure part of Body; the readings stay.
  public func saveShowBloodPressure(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite([("show_blood_pressure", on)], now: now)
  }

  /// Settings → Food: the µ? marker on foods without micronutrients.
  public func saveMicrosMarker(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite([("show_micros_missing", on)], now: now)
  }

  /// Settings → Substances: show Caffeine, Nicotine, Night out and Supplements.
  public func saveSubstanceSwitches(
    caffeine: Bool, nicotine: Bool, nightOut: Bool, supplements: Bool, now: Date = Date()
  ) throws {
    try settingsWrite(
      [("show_caffeine", caffeine), ("show_nicotine", nicotine), ("show_night_out", nightOut), ("show_supplements", supplements)],
      now: now)
  }

  /// Settings → Substances → Log alcohol: on the Substances tab (true) or through Food (false).
  public func saveAlcoholOnSubstances(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite([("alcohol_on_substances", on)], now: now)
  }

  /// Settings → Supplements on Today Tab: when the AM and PM lists show on
  /// Today, in minutes since midnight; nil = that list isn't shown. A list
  /// turned off keeps its saved time, so switching back on brings it back.
  public func saveTodayLists(amUntil: Int?, pmFrom: Int?, now: Date = Date()) throws {
    try SettingsChecks.halfHour(amUntil, max: 1440, "AM")
    try SettingsChecks.halfHour(pmFrom, max: 1410, "PM")
    var columns: ProfileColumns = [("today_am", amUntil != nil), ("today_pm", pmFrom != nil)]
    if let amUntil { columns.append(("today_am_until", amUntil)) }
    if let pmFrom { columns.append(("today_pm_from", pmFrom)) }
    try settingsWrite(columns, now: now)
  }

  /// Settings → Appearance: the accent colour (nil = the default orange).
  public func saveAccentColor(_ color: String?, now: Date = Date()) throws {
    var hex: String?
    if let color {
      hex = Accent.normalizeHex(color)
      if hex == nil { throw InputError(description: "That isn't a colour (#rrggbb).") }
    }
    try settingsWrite([("accent_color", hex)], now: now)
  }

  /// Settings → Restore defaults (2026-11-16): every switch and choice
  /// back to the database's default in one update, so it's all or nothing
  /// and the history keeps one row. Kept: Profile (sex, birth date,
  /// height), the supplement lists' layout (Daily or AM and PM moves
  /// items), the photo poses and schedule, your own half-life number (only
  /// the choice goes back to your nights).
  public func restoreDefaultSettings(now: Date = Date()) throws {
    try settingsWrite(
      [
        ("rest_after_last_set", false), ("show_rir", false), ("show_micros_missing", false), ("show_caffeine", true),
        ("show_nicotine", true), ("show_night_out", true), ("show_supplements", true),
        ("caffeine_free_level", CaffeineLevel.normal.rawValue), ("caffeine_half_life_source", HalfLifeSource.nights.rawValue),
        ("alcohol_on_substances", false), ("today_am", true), ("today_pm", true),
        ("today_am_until", SettingsHome.TodayLists.defaultAmUntil), ("today_pm_from", SettingsHome.TodayLists.defaultPmFrom),
        ("show_blood_pressure", false), ("show_photos", true), ("accent_color", nil),
      ], now: now)
  }

  /// Settings → Substances: one Daily list or AM and PM. On: the PM list's
  /// items move to the end of AM (one already on AM stays once; logs are
  /// never touched). Off: nothing moves.
  public func saveSupplementDaily(_ on: Bool, now: Date = Date()) throws {
    try settingsWrite(
      [("supplement_daily", on)], now: now,
      also: { db, stamp in
        guard on else { return }
        // Already on AM: the PM copy goes.
        try db.execute(
          sql: """
            DELETE FROM intake_routine_items WHERE routine = 'pm' AND EXISTS (
              SELECT 1 FROM intake_routine_items am
              WHERE am.routine = 'am' AND am.user_id = intake_routine_items.user_id
                AND (am.product_id = intake_routine_items.product_id OR am.food_id = intake_routine_items.food_id))
            """)
        let last = try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(position), -1) FROM intake_routine_items WHERE routine = 'am'") ?? -1
        let moving = try String.fetchAll(
          db, sql: "SELECT id FROM intake_routine_items WHERE routine = 'pm' ORDER BY position, created_at, id")
        for (n, id) in moving.enumerated() {
          try db.execute(
            sql: "UPDATE intake_routine_items SET routine = 'am', position = ?, updated_at = ? WHERE id = ?",
            arguments: [last + n + 1, stamp, id])
        }
      })
  }
}
