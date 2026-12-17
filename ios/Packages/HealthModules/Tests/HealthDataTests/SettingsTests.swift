// Step 8a: the Settings readout (defaults, mapping, Apple Health's latest
// samples), each Settings write (its row and checks). The Oura calls and
// the callback URL: OuraRemoteTests.swift.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
/// 2026-11-07 10:00 in Helsinki (08:00Z).
private let morning = Date(timeIntervalSince1970: 1_794_038_400)

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func write<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T { try database.writer.write(update) }
private func profile(_ database: LocalDatabase) throws -> Row {
  try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM profile") })
}
private func settings(_ database: LocalDatabase) throws -> SettingsHome { try read(database) { try Readouts.settings($0) } }

/// A profile row as the server has it (every column), with `overrides` merged in.
private func profileRow(_ overrides: [String: Any] = [:]) -> String {
  var row: [String: Any] = [
    "user_id": user, "sex": NSNull(), "birth_date": NSNull(), "height_cm": NSNull(), "show_micros_missing": false,
    "updated_at": "2026-11-01T08:00:00+00:00", "caffeine_half_life_h": NSNull(), "caffeine_half_life_at": NSNull(),
    "rest_after_last_set": false, "today_am": true, "today_am_until": 840, "today_pm": true, "today_pm_from": 1080,
    "show_caffeine": true, "show_nicotine": true, "show_night_out": true, "supplement_daily": false,
    "accent_color": NSNull(), "alcohol_on_substances": false, "show_rir": true, "show_supplements": true, "show_photos": true, "show_blood_pressure": false,
    "caffeine_free_level": "normal",
    "caffeine_half_life_source": "nights",
  ]
  for (k, v) in overrides { row[k] = v }
  return String(decoding: try! JSONSerialization.data(withJSONObject: [row]), as: UTF8.self)
}

@Suite struct SettingsReadoutTests {
  @Test func withoutRowsTheWebsDefaults() throws {
    let s = try settings(try memoryDatabase())
    #expect(s.profile == .init(sex: nil, birthDate: nil, heightCm: nil, showMicrosMissing: false, restAfterLastSet: false, accentColor: nil))
    #expect(s.substances == SubstanceSettings())
    #expect(s.todayLists == .init(amUntil: 840, pmFrom: 1080, amUntilSaved: 840, pmFromSaved: 1080))
    #expect(s.oura == nil)
  }

  @Test func mapsTheProfileRow() throws {
    let database = try memoryDatabase()
    try write(database) { db in
      try insert(
        db, "profile",
        json: profileRow([
          "sex": "female", "birth_date": "1990-05-17", "height_cm": 172.5, "show_micros_missing": true,
          "rest_after_last_set": true, "today_am": false, "today_am_until": 780, "today_pm_from": 1140,
          "show_caffeine": false, "supplement_daily": true, "alcohol_on_substances": true, "accent_color": "#1a73e8",
          "show_rir": false, "show_supplements": false,
        ]))
    }
    let s = try settings(database)
    #expect(s.profile.sex == "female" && s.profile.birthDate == "1990-05-17" && s.profile.heightCm == 172.5)
    #expect(s.profile.showMicrosMissing && s.profile.restAfterLastSet && s.profile.accentColor == "#1a73e8")
    #expect(!s.substances.caffeine && s.substances.nicotine && s.substances.nightOut)
    #expect(s.substances.dailyList && s.substances.alcoholOnSubstances)
    #expect(!s.profile.showRir && !s.substances.supplements)
    // The AM list is off but keeps its time.
    #expect(s.todayLists == .init(amUntil: nil, pmFrom: 1140, amUntilSaved: 780, pmFromSaved: 1140))
  }

  @Test func ouraIsRead() throws {
    let database = try memoryDatabase()
    try write(database) { db in
      try insert(
        db, "oura_connection",
        json: """
          [{"user_id":"\(user)","connected_at":"2026-10-20T09:00:00+00:00","last_sync_at":"2026-11-09T08:30:00.123456+00:00",
            "last_error":"Rate limited","sync_started_at":null,"activity_backfill_at":null,"history_from":"2024-08-31",
            "history_done_at":"2026-10-21T09:00:00+00:00"}]
          """)
    }
    let s = try settings(database)
    let o = try #require(s.oura)
    #expect(o.connectedAt == Timestamp.parse("2026-10-20T09:00:00+00:00"))
    #expect(o.lastSyncAt == Timestamp.parse("2026-11-09T08:30:00.123456+00:00"))
    #expect(o.historyFrom == "2024-08-31" && o.lastError == "Rate limited")
    #expect(o.historyDoneAt == Timestamp.parse("2026-10-21T09:00:00+00:00"))
  }
}

@Suite struct SettingsWriteTests {
  @Test func saveProfileWritesOnlyItsColumns() throws {
    let database = try memoryDatabase()
    try write(database) { try insert($0, "profile", json: profileRow(["show_micros_missing": true])) }
    try database.saveProfile(sex: "male", birthDate: "1988-02-29", heightCm: 180.04, now: morning)
    #expect(try profile(database)["updated_at"] as String == "2026-11-07T08:00:00.000Z")
    let s = try settings(database)
    // Saved as typed (docs/audit-save-failures-plan.md step 3; was 180).
    #expect(s.profile.sex == "male" && s.profile.birthDate == "1988-02-29" && s.profile.heightCm == 180.04)
    try database.saveProfile(sex: "male", birthDate: "1988-02-29", heightCm: 180.25, now: morning)
    #expect(try settings(database).profile.heightCm == 180.25)
    // The µ? marker stays as it was.
    #expect(s.profile.showMicrosMissing)
    // Clearing saves nulls.
    try database.saveProfile(sex: nil, birthDate: nil, heightCm: nil, now: morning)
    let cleared = try profile(database)
    #expect(cleared["sex"] as String? == nil && cleared["birth_date"] as String? == nil && cleared["height_cm"] as Double? == nil)
  }

  @Test func profileChecksUseTheWebsTexts() throws {
    let database = try memoryDatabase()
    func message(_ f: () throws -> Void) -> String? {
      do { try f() } catch let e as InputError { return e.description } catch { return "\(error)" }
      return nil
    }
    #expect(message { try database.saveProfile(sex: "x", birthDate: nil, heightCm: nil) } == "Bad sex value")
    #expect(message { try database.saveProfile(sex: "Female", birthDate: nil, heightCm: nil) } == "Bad sex value")
    for ok in ["female", "male", "intersex", "unspecified"] {
      #expect(message { try database.saveProfile(sex: ok, birthDate: nil, heightCm: nil) } == nil, "\(ok)")
    }
    #expect(message { try database.saveProfile(sex: nil, birthDate: "1990-02-30", heightCm: nil) } == "Bad birth date")
    #expect(message { try database.saveProfile(sex: nil, birthDate: "1990-2-3", heightCm: nil) } == "Bad birth date")
    #expect(message { try database.saveProfile(sex: nil, birthDate: "2023-02-29", heightCm: nil) } == "Bad birth date")
    #expect(message { try database.saveProfile(sex: nil, birthDate: "2024-02-29", heightCm: nil) } == nil)
    #expect(message { try database.saveProfile(sex: nil, birthDate: nil, heightCm: 99.9) } == "Height must be 100–250 cm")
    #expect(message { try database.saveProfile(sex: nil, birthDate: nil, heightCm: 250.5) } == "Height must be 100–250 cm")
    #expect(message { try database.saveProfile(sex: nil, birthDate: nil, heightCm: .nan) } == "Height must be 100–250 cm")
    #expect(message { try database.saveTodayLists(amUntil: 845, pmFrom: nil) } == "Bad AM time")
    #expect(message { try database.saveTodayLists(amUntil: 270, pmFrom: nil) } == "Bad AM time")
    #expect(message { try database.saveTodayLists(amUntil: 1470, pmFrom: nil) } == "Bad AM time")
    #expect(message { try database.saveTodayLists(amUntil: 1440, pmFrom: nil) } == nil)
    #expect(message { try database.saveTodayLists(amUntil: nil, pmFrom: 1440) } == "Bad PM time")
    #expect(message { try database.saveTodayLists(amUntil: nil, pmFrom: 1410) } == nil)
    #expect(message { try database.saveAccentColor("orange") } == "That isn't a colour (#rrggbb).")
    #expect(message { try database.saveAccentColor("#12345") } == "That isn't a colour (#rrggbb).")
  }

  @Test func theSwitchesEachWriteTheirOwnColumn() throws {
    let database = try memoryDatabase()
    try database.saveRestAfterLastSet(true, now: morning)
    try database.saveMicrosMarker(true, now: morning)
    try database.saveSubstanceSwitches(caffeine: false, nicotine: true, nightOut: false, supplements: false, now: morning)
    try database.saveAlcoholOnSubstances(true, now: morning)
    try database.saveShowRir(false, now: morning)
    try database.saveShowPhotos(false, now: morning)
    // The row was made with the defaults for everything else.
    let s = try settings(database)
    #expect(s.profile.restAfterLastSet && s.profile.showMicrosMissing && s.substances.alcoholOnSubstances)
    #expect(!s.substances.caffeine && s.substances.nicotine && !s.substances.nightOut && !s.substances.dailyList)
    #expect(!s.substances.supplements && !s.profile.showRir)
    #expect(s.todayLists == .init(amUntil: 840, pmFrom: 1080, amUntilSaved: 840, pmFromSaved: 1080))
    #expect(!s.photos.shown)
  }

  @Test func theCaffeineFreeLevelIsSavedAndRead() throws {
    let database = try memoryDatabase()
    #expect(try settings(database).substances.caffeineFreeLevel == .normal)
    try database.saveCaffeineFreeLevel(.liberal, now: morning)
    #expect(try profile(database)["caffeine_free_level"] as String == "liberal")
    #expect(try settings(database).substances.caffeineFreeLevel == .liberal)
  }

  @Test func theHalfLifeChoiceIsSavedExactlyAndUsed() throws {
    let database = try memoryDatabase()
    #expect(try settings(database).substances.halfLifeH == 4)
    // A fitted half-life from Insights is kept once, then used from your nights.
    #expect(try database.keepCaffeineHalfLife(5.5, now: morning))
    #expect(try !database.keepCaffeineHalfLife(5.5, now: morning))
    #expect(try settings(database).substances.halfLifeH == 5.5)
    try database.saveCaffeineHalfLife(.own, ownH: 6.25, now: morning)
    let s = try settings(database).substances
    #expect(s.halfLifeSource == .own && s.ownHalfLifeH == 6.25 && s.halfLifeH == 6.25)
    try database.saveCaffeineHalfLife(.average, now: morning)
    let avg = try settings(database).substances
    #expect(avg.halfLifeH == 4 && avg.ownHalfLifeH == 6.25)
    #expect(throws: InputError.self) { try database.saveCaffeineHalfLife(.own, ownH: 0.5, now: morning) }
    #expect(throws: InputError.self) { try database.saveCaffeineHalfLife(.own, now: morning) }
    #expect(try profile(database)["caffeine_half_life_own_h"] as Double == 6.25)
  }

  @Test func restoreDefaultsResetsTheSwitchesAndKeepsTheProfile() throws {
    let database = try memoryDatabase()
    try database.saveProfile(sex: "female", birthDate: "1990-05-01", heightCm: 172.5, now: morning)
    try database.saveRestAfterLastSet(true, now: morning)
    try database.saveShowRir(true, now: morning)
    try database.saveMicrosMarker(true, now: morning)
    try database.saveSubstanceSwitches(caffeine: false, nicotine: false, nightOut: false, supplements: false, now: morning)
    try database.saveCaffeineFreeLevel(.liberal, now: morning)
    try database.saveCaffeineHalfLife(.own, ownH: 6.25, now: morning)
    try database.saveAlcoholOnSubstances(true, now: morning)
    try database.saveTodayLists(amUntil: nil, pmFrom: 1200, now: morning)
    try database.saveShowBloodPressure(true, now: morning)
    try database.saveShowPhotos(false, now: morning)
    try database.saveAccentColor("#123456", now: morning)
    try database.saveSupplementDaily(true, now: morning)

    try database.restoreDefaultSettings(now: morning)

    let s = try settings(database)
    #expect(s.profile.sex == "female" && s.profile.birthDate == "1990-05-01" && s.profile.heightCm == 172.5)
    #expect(!s.profile.restAfterLastSet && !s.profile.showRir && !s.profile.showMicrosMissing && !s.profile.showBloodPressure)
    #expect(s.profile.accentColor == nil && s.photos.shown)
    let sub = s.substances
    #expect(sub.caffeine && sub.nicotine && sub.nightOut && sub.supplements && !sub.alcoholOnSubstances)
    #expect(sub.caffeineFreeLevel == .normal && sub.halfLifeSource == .nights && sub.ownHalfLifeH == 6.25)
    #expect(s.todayLists == .init(amUntil: 840, pmFrom: 1080, amUntilSaved: 840, pmFromSaved: 1080))
    // The list layout stays: changing it moves items.
    #expect(sub.dailyList)
  }

  @Test func todayListsKeepASavedTimeWhenOff() throws {
    let database = try memoryDatabase()
    try write(database) { try insert($0, "profile", json: profileRow()) }
    try database.saveTodayLists(amUntil: nil, pmFrom: 1140, now: morning)
    // today_am_until isn't changed for the list that is off.
    let first = try profile(database)
    #expect(!(first["today_am"] as Bool) && first["today_am_until"] as Int == 840 && first["today_pm_from"] as Int == 1140)
    #expect(try settings(database).todayLists == .init(amUntil: nil, pmFrom: 1140, amUntilSaved: 840, pmFromSaved: 1140))
    try database.saveTodayLists(amUntil: 780, pmFrom: nil, now: morning)
    #expect(try settings(database).todayLists == .init(amUntil: 780, pmFrom: nil, amUntilSaved: 780, pmFromSaved: 1140))
  }

  @Test func accentIsNormalisedAndCanBeCleared() throws {
    let database = try memoryDatabase()
    try database.saveAccentColor(" #1A73E8 ", now: morning)
    #expect(try profile(database)["accent_color"] as String? == "#1a73e8")
    #expect(try settings(database).profile.accentColor == "#1a73e8")
    try database.saveAccentColor(nil, now: morning)
    #expect(try settings(database).profile.accentColor == nil)
  }

  /// Step 3: the phone keeps the profile's history itself, as the server's
  /// trigger did: a row on the first save and on each change, none for a
  /// save that changes nothing.
  @Test func eachChangeKeepsAHistoryRow() throws {
    let database = try memoryDatabase()
    let history = { try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM profile_history") ?? 0 } }
    try database.saveRestAfterLastSet(true, now: morning)
    #expect(try history() == 1)
    try database.saveRestAfterLastSet(false, now: morning)
    #expect(try history() == 2)
    try database.saveRestAfterLastSet(false, now: morning.addingTimeInterval(60))
    #expect(try history() == 2)
    let data = try #require(try read(database) { try String.fetchOne($0, sql: "SELECT data FROM profile_history ORDER BY changed_at DESC, rowid DESC LIMIT 1") })
    #expect(data.contains(#""rest_after_last_set":false"#))
  }

  // MARK: - One Daily list

  private func cabinet() throws -> LocalDatabase {
    let database = try memoryDatabase()
    try write(database) { db in
      try insert(db, "profile", json: profileRow())
      try insert(
        db, "intake_products",
        json: """
          [{"id":"vitd","user_id":"\(user)","substance":"supplement","name":"Vitamin D","unit":"dose","default_dose":1,
            "content":[],"archived":false,"position":0,"created_at":"2026-10-01T00:00:00+00:00"},
           {"id":"mg","user_id":"\(user)","substance":"supplement","name":"Magnesium","unit":"dose","default_dose":1,
            "content":[],"archived":false,"position":1,"created_at":"2026-10-01T00:00:00+00:00"}]
          """)
      try insert(
        db, "foods",
        json: """
          [{"id":"fish","user_id":"\(user)","name":"Fish oil","kcal_100g":900,"protein_100g":0,"carbs_100g":0,"fat_100g":100,
            "default_grams":1,"archived":false,"created_at":"2026-10-01T00:00:00+00:00","unit":"g","micros":[],
            "substance":"supplement","serving":1,"kcal_auto":false}]
          """)
      try insert(
        db, "intake_routine_items",
        json: """
          [{"id":"am1","user_id":"\(user)","routine":"am","product_id":"vitd","food_id":null,"position":0,"created_at":"2026-10-01T00:00:00+00:00"},
           {"id":"pm1","user_id":"\(user)","routine":"pm","product_id":"vitd","food_id":null,"position":0,"created_at":"2026-10-01T00:00:00+00:00"},
           {"id":"pm2","user_id":"\(user)","routine":"pm","product_id":"mg","food_id":null,"position":1,"created_at":"2026-10-01T00:00:00+00:00"},
           {"id":"pm3","user_id":"\(user)","routine":"pm","product_id":null,"food_id":"fish","position":2,"created_at":"2026-10-01T00:00:00+00:00"}]
          """)
    }
    return database
  }

  private func items(_ database: LocalDatabase) throws -> [String] {
    try read(database) {
      try Row.fetchAll($0, sql: "SELECT id, routine, position FROM intake_routine_items ORDER BY routine, position, id")
        .map { "\($0["id"] as String):\($0["routine"] as String):\($0["position"] as Int)" }
    }
  }

  @Test func dailyMovesThePmListOntoAm() throws {
    let database = try cabinet()
    try database.saveSupplementDaily(true, now: morning)
    // pm1 was already on AM (its copy goes); the others follow AM's end in order.
    #expect(try items(database) == ["am1:am:0", "pm2:am:1", "pm3:am:2"])
    #expect(try settings(database).substances.dailyList)
  }

  /// As the server's set_supplement_daily: on again moves nothing more, and
  /// off leaves the items where they are.
  @Test func repeatingDailyKeepsTheMovedItemsAndTurningItOffLeavesThem() throws {
    let database = try cabinet()
    try database.saveSupplementDaily(true, now: morning)
    try database.saveSupplementDaily(true, now: morning)
    #expect(try items(database) == ["am1:am:0", "pm2:am:1", "pm3:am:2"])
    try database.saveSupplementDaily(false, now: morning)
    #expect(try items(database) == ["am1:am:0", "pm2:am:1", "pm3:am:2"])
    #expect(try !settings(database).substances.dailyList)
  }
}
