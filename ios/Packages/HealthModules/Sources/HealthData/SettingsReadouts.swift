// Settings' readout (step 8a), from the local database only: the profile row
// (with its defaults when there is no row), the Oura connection row, and when Apple Health
// last sent each kind (runs are hidden).
import Foundation
import GRDB
import HealthCore

public struct SettingsHome: Sendable, Equatable {
  /// Settings → Profile, Food (µ?), Train and Appearance.
  public struct Profile: Sendable, Equatable {
    /// "female", "male", "intersex", "unspecified" (Prefer not to say) or nil.
    public let sex: String?
    /// "YYYY-MM-DD".
    public let birthDate: String?
    public let heightCm: Double?
    public let showMicrosMissing: Bool
    public let restAfterLastSet: Bool
    /// "#rrggbb", nil = the default orange.
    public let accentColor: String?
    /// Settings → Train → Show RIR (off by default since 2026-11-13).
    public let showRir: Bool
    /// Settings → Body → Show Blood pressure (off by default).
    public let showBloodPressure: Bool

    public init(
      sex: String?, birthDate: String?, heightCm: Double?, showMicrosMissing: Bool, restAfterLastSet: Bool, accentColor: String?,
      showRir: Bool = false, showBloodPressure: Bool = false
    ) {
      self.sex = sex
      self.birthDate = birthDate
      self.heightCm = heightCm
      self.showMicrosMissing = showMicrosMissing
      self.restAfterLastSet = restAfterLastSet
      self.accentColor = accentColor
      self.showRir = showRir
      self.showBloodPressure = showBloodPressure
    }
  }

  /// When Today shows the AM and PM supplement lists, in minutes since
  /// midnight. nil = that list isn't shown on Today; the saved time is kept
  /// either way, so switching back on brings it back.
  public struct TodayLists: Sendable, Equatable {
    public let amUntil: Int?
    public let pmFrom: Int?
    public let amUntilSaved: Int
    public let pmFromSaved: Int

    public static let defaultAmUntil = 14 * 60
    public static let defaultPmFrom = 18 * 60

    public init(amUntil: Int?, pmFrom: Int?, amUntilSaved: Int, pmFromSaved: Int) {
      self.amUntil = amUntil
      self.pmFrom = pmFrom
      self.amUntilSaved = amUntilSaved
      self.pmFromSaved = pmFromSaved
    }
  }

  /// The Oura connection row; the whole value is nil when not connected.
  public struct OuraConnection: Sendable, Equatable {
    public let connectedAt: Date?
    public let lastSyncAt: Date?
    /// The first day of the history saved so far, "YYYY-MM-DD".
    public let historyFrom: String?
    public let historyDoneAt: Date?
    public let lastError: String?

    public init(connectedAt: Date?, lastSyncAt: Date?, historyFrom: String?, historyDoneAt: Date?, lastError: String?) {
      self.connectedAt = connectedAt
      self.lastSyncAt = lastSyncAt
      self.historyFrom = historyFrom
      self.historyDoneAt = historyDoneAt
      self.lastError = lastError
    }
  }

  public let profile: Profile
  /// Caffeine, nicotine, Night out, Supplements, the Daily list
  /// (`dailyList`) and Log alcohol (`alcoholOnSubstances`).
  public let substances: SubstanceSettings
  public let todayLists: TodayLists
  public let oura: OuraConnection?
  /// Settings → Progress photos (step 8b1), with Show Progress photos (`shown`).
  public let photos: PhotoSettings

  public init(
    profile: Profile, substances: SubstanceSettings, todayLists: TodayLists, oura: OuraConnection?,
    photos: PhotoSettings = .defaults
  ) {
    self.profile = profile
    self.substances = substances
    self.todayLists = todayLists
    self.oura = oura
    self.photos = photos
  }
}

extension Readouts {
  public func settings() -> Values<SettingsHome> {
    // .all: the last Oura fetch's time is in local_meta.
    observeValue(watching: WatchedTables.all) { db in try Self.settings(db) }
  }

  static func settings(_ db: Database) throws -> SettingsHome {
    let p = try Row.fetchOne(db, sql: "SELECT * FROM profile LIMIT 1")
    let profile = SettingsHome.Profile(
      sex: p?["sex"], birthDate: p?["birth_date"], heightCm: p.flatMap { num($0, "height_cm") },
      showMicrosMissing: p?["show_micros_missing"] ?? false, restAfterLastSet: p?["rest_after_last_set"] ?? false,
      // getProfile reads it through normalizeHex.
      accentColor: Accent.normalizeHex(p?["accent_color"]), showRir: p?["show_rir"] ?? false,
      showBloodPressure: p?["show_blood_pressure"] ?? false)
    let amSaved: Int = p?["today_am_until"] ?? SettingsHome.TodayLists.defaultAmUntil
    let pmSaved: Int = p?["today_pm_from"] ?? SettingsHome.TodayLists.defaultPmFrom
    let amOn: Bool = p?["today_am"] ?? true
    let pmOn: Bool = p?["today_pm"] ?? true
    let lists = SettingsHome.TodayLists(
      amUntil: amOn ? amSaved : nil, pmFrom: pmOn ? pmSaved : nil, amUntilSaved: amSaved, pmFromSaved: pmSaved)
    let (substances, _) = try substanceSettings(db)

    let o = try Row.fetchOne(db, sql: "SELECT * FROM oura_connection LIMIT 1")
    let oura = try o.map { r in
      SettingsHome.OuraConnection(
        connectedAt: (r["connected_at"] as String?).flatMap(Timestamp.parse),
        lastSyncAt: try LocalDatabase.ouraFetchedAt(db) ?? (r["last_sync_at"] as String?).flatMap(Timestamp.parse),
        historyFrom: r["history_from"],
        historyDoneAt: (r["history_done_at"] as String?).flatMap(Timestamp.parse), lastError: r["last_error"])
    }

    return SettingsHome(
      profile: profile, substances: substances, todayLists: lists, oura: oura, photos: try photoSettings(db))
  }
}
