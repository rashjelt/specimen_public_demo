// The saves the step 3 update undid (PhoneRulesMigration): one line each,
// worded as the Not saved list worded them, kept in local_meta until the
// one-time card's OK.
import Foundation
import GRDB
import HealthCore

public enum UndoneSaves {
  static let key = "undone_saves"

  static func store(_ lines: [String], in db: Database) throws {
    guard !lines.isEmpty else { return }
    let data = try JSONSerialization.data(withJSONObject: lines)
    try db.execute(
      sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
      arguments: [key, String(decoding: data, as: UTF8.self)])
  }

  static func read(_ db: Database) throws -> [String] {
    guard let text = try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key]) else {
      return []
    }
    return (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String]) ?? []
  }

  /// One save's line from its outbox kind and arguments (JSON).
  static func line(kind: String, args: String) -> String {
    if let fixed = fixed[kind] { return fixed }
    let a = (try? JSONSerialization.jsonObject(with: Data(args.utf8))) as? [String: Any] ?? [:]
    func text(_ k: String, in object: [String: Any] = a) -> String { object[k] as? String ?? "" }
    func number(_ k: String) -> Double? { (a[k] as? NSNumber)?.doubleValue }
    let name = text("name")
    let restored = (a["archived"] as? Bool) == false
    switch kind {
    case "addWeight": return "Weight \(Format.kg(number("kg"))) kg"
    case "updateWeight": return "Weight changed to \(Format.kg(number("kg"))) kg"
    case "addBloodPressure": return "Blood pressure \(Int(number("systolic") ?? 0))/\(Int(number("diastolic") ?? 0))"
    case "updateBloodPressure":
      return "Blood pressure changed to \(Int(number("systolic") ?? 0))/\(Int(number("diastolic") ?? 0))"
    case "saveSessionSets": return "Gym session (\((a["sets"] as? [Any])?.count ?? 0) sets)"
    case "createExercise": return "New exercise: \(name)"
    case "updateExercise": return "Exercise: \(name)"
    case "createTemplate": return "New template: \(name)"
    case "renameTemplate": return "Template name: \(name)"
    case "setTemplateArchived": return restored ? "Restore a template" : "Archive a template"
    case "logEntry": return "Food log: \(name)"
    case "updateEntry": return "Edit a food log: \(name)"
    case "createFood": return "New ingredient: \(text("name", in: a["food"] as? [String: Any] ?? [:]))"
    case "updateFood": return "Ingredient: \(text("name", in: a["food"] as? [String: Any] ?? [:]))"
    case "setFoodArchived": return restored ? "Restore an ingredient" : "Hide an ingredient"
    case "setMealArchived": return restored ? "Restore a saved meal" : "Hide a saved meal"
    case "saveMeal": return "Saved meal: \(name)"
    case "setFoodDayMark": return "Fasting day \(Format.dayMonth(text("day")))"
    case "recordSuggestion":
      let row = a["row"] as? [String: Any] ?? a
      return "\(text("status", in: row) == "declined" ? "Declined" : "Accepted") suggestion: \(text("name", in: row))"
    case "keepGoalSnapshot": return "Calorie goal \(Format.dayMonth(text("day")))"
    case "logIntake": return "Log: \(name)"
    case "saveIntakeProduct", "saveSubstanceFood": return "Item: \(name)"
    case "setRoutineItems": return "A supplement list"
    case "postponePhotoDay": return "Moving the photo day"
    case "savePhoto": return "Progress photo"
    default: return kind
    }
  }

  /// The lines that read the same every time.
  static let fixed: [String: String] = [
    "deleteWeight": "Delete a weigh-in",
    "deleteBloodPressure": "Delete a blood pressure reading",
    "updateExerciseSettings": "Exercise rest time or note",
    "setSessionExercises": "A workout's exercises",
    "changeTemplateExercise": "Changing the template",
    "startSession": "Start a workout",
    "deleteSession": "Delete a workout",
    "updateTemplateExercise": "Template sets and reps",
    "updateExerciseIncrement": "Exercise weight step",
    "updateExerciseMuscles": "Exercise muscles",
    "moveTemplateExercise": "Template order",
    "removeTemplateExercise": "Remove from the template",
    "deleteTemplate": "Delete a template",
    "setSessionTemplate": "A workout's template",
    "setTemplatePosition": "Template order",
    "deleteExercise": "Delete an exercise",
    "deleteEntry": "Delete a food log",
    "setEatenAt": "A meal's time",
    "saveTargets": "Food goals",
    "deleteIntake": "Remove a log",
    "setLogTime": "A log's time",
    "startNight": "Start a night out",
    "endNight": "End a night out",
    "settleNight": "End a night out",
    "resumeNight": "Resume a night out",
    "deleteNight": "Delete a night out",
    "confirmNight": "When a night out ended",
    "setSubstanceArchived": "Restore an item",
    "deleteSubstance": "Delete an item",
    "setSupplementSwitches": "A supplement's switches",
    "setRoutineSchedule": "How often a supplement is due",
    "skipRoutine": "Skipping a supplement",
    "unskipRoutine": "Undoing a skip",
    "saveProfile": "Profile",
    "saveRestAfterLastSet": "Rest timer after the last set",
    "saveMicrosMarker": "Marker for foods without micronutrients",
    "saveSubstanceSwitches": "Substances shown",
    "saveAlcoholOnSubstances": "Where alcohol is logged",
    "saveTodayLists": "Supplements on Today",
    "saveAccentColor": "Accent color",
    "saveSupplementDaily": "One Daily supplement list",
    "saveShowRir": "Show RIR",
    "saveShowPhotos": "Show Progress photos",
    "saveShowBloodPressure": "Show Blood pressure",
    "saveCaffeineFreeLevel": "Caffeine-free night",
    "saveCaffeineHalfLife": "Caffeine half-life",
    "keepCaffeineHalfLife": "Your caffeine half-life from your nights",
    "deletePhoto": "Delete a progress photo",
    "savePhotoSettings": "Progress photo settings",
    "removePhotoFiles": "Remove a discarded photo's files",
  ]
}

extension LocalDatabase {
  /// The lines for the one-time Not saved card; empty once it's been seen.
  public func undoneSaves() throws -> [String] {
    try writer.read { try UndoneSaves.read($0) }
  }

  /// The card's OK: it doesn't come back.
  public func clearUndoneSaves() throws {
    try writer.write { try $0.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [UndoneSaves.key]) }
  }
}
