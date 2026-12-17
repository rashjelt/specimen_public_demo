// One action, one transaction (docs/audit-save-failures-plan.md step 2,
// answer 3a): an action that saves to several tables runs their bodies (the
// static `…(_ db: Database, …)` functions next to each single save) in one
// `writer.write`, so a failure leaves none of it saved and a retry can't
// save half of it twice. Reads it needs run inside that write: GRDB
// crashes on a read or write nested in a write.
import Foundation
import GRDB
import HealthCore

/// "… and update template" with a workout's exercise change.
public struct TemplateChange: Equatable, Sendable {
  public let templateId: String
  public let from: String?
  public let to: String?
  public init(templateId: String, from: String?, to: String?) {
    self.templateId = templateId
    self.from = from
    self.to = to
  }
}

/// A supplement's Affects sleep and Show in Insights, as saved
/// (`setSupplementSwitches`).
public struct SupplementSwitchesInput: Equatable, Sendable {
  public let affectsSleepHours: Double?
  public let halfLifeHours: Double?
  public let positive: Bool
  public let inInsights: Bool
  public init(affectsSleepHours: Double?, halfLifeHours: Double?, positive: Bool, inInsights: Bool) {
    self.affectsSleepHours = affectsSleepHours
    self.halfLifeHours = halfLifeHours
    self.positive = positive
    self.inInsights = inInsights
  }
}

/// A supplement's list and How often, saved with it (finding 2).
public struct SupplementLists: Equatable, Sendable {
  public let placement: Placement
  /// On a list: nil = daily, else every X days (.nan: not a number). Off
  /// every list the schedule stays.
  public let everyDays: Double?
  /// A changed schedule counts from this day.
  public let startDay: String
  public init(placement: Placement, everyDays: Double?, startDay: String) {
    self.placement = placement
    self.everyDays = everyDays
    self.startDay = startDay
  }
  public var onList: Bool { [.am, .pm, .both].contains(placement) }
  /// Save waits while Every X days isn't a number (answer 5a).
  public var ready: Bool { !(onList && everyDays?.isNaN == true) }
}

// MARK: - Food

extension LocalDatabase {
  /// An accepted suggestion logged with its record (Suggest a meal and its
  /// Edit before logging). Returns the entry's id.
  @discardableResult
  public func logSuggestedMeal(
    day: String, name: String, mealId: String?, items: [MealItemInput], chosenTime: Date?, nights: [NightWindow] = [],
    suggestion: SuggestionRecord, now: Date = Date()
  ) throws -> String {
    if items.isEmpty { throw InputError(description: "Nothing to log") }
    let cleanName = try FoodChecks.text(name, 200, "Name")
    let id = UUID().uuidString.lowercased()
    let eatenAt = Self.eatenAtFor(day: day, chosen: chosenTime, now: now, nights: nights)
    let userId = userId
    try writer.write { db in
      try Self.insertEntry(
        db, userId: userId, id: id, day: day, name: cleanName, mealId: mealId, eatenAt: eatenAt, routine: nil, items: items,
        saveAsMeal: false, now: now)
      try Self.recordSuggestion(db, userId: userId, suggestion.withEntry(id), now: now)
    }
    return id
  }

  /// A logged meal's Save: its name and items (nil: unchanged; empty
  /// deletes it) and its time (nil: unchanged, .some(nil): none).
  public func editEntry(id: String, name: String, items: [MealItemInput]?, eatenAt: String??, now: Date = Date()) throws {
    let cleanName = try items.map { $0.isEmpty ? name : try FoodChecks.text(name, 200, "Name") }
    let userId = userId
    try writer.write { db in
      if let items, let cleanName {
        try Self.updateEntry(db, userId: userId, id: id, name: cleanName, items: items, now: now)
        if items.isEmpty { return }
      }
      if let eatenAt { try Self.setEatenAt(db, id: id, eatenAt: eatenAt, now: now) }
    }
  }
}

// MARK: - Gym

extension LocalDatabase {
  /// A new exercise at the end of the template: the exercise, its place and
  /// its sets and reps.
  public func addExerciseToTemplate(templateId: String, exercise: NewExercise, numbers: TemplateNumbers, now: Date = Date())
    throws
  {
    try TrainChecks.check(exercise)
    try TrainChecks.template(numbers)
    let userId = userId
    try writer.write { db in
      try Self.insertExercise(db, exercise, userId: userId, now: now)
      if let row = try Self.changeTemplateExercise(db, userId: userId, templateId: templateId, from: nil, to: exercise.id, now: now) {
        try Self.updateTemplateExercise(db, id: row, numbers: numbers, now: now)
      }
    }
  }

  /// A copy of a template under a new name: its exercises in order with
  /// their sets and reps. Returns the copy's id.
  @discardableResult
  public func duplicateTemplate(id: String, name: String, now: Date = Date()) throws -> String {
    let userId = userId
    return try writer.write { db in
      guard let source = try Readouts.template(db, id: id) else { throw InputError(description: "This template was deleted") }
      let copy = try Self.createTemplate(db, userId: userId, name: name, now: now)
      for item in source.items {
        try Self.addToTemplate(
          db, userId: userId, copy, exerciseId: item.exercise.id,
          numbers: TemplateNumbers(targetSets: item.targetSets, repLow: item.repLow, repHigh: item.repHigh), now: now)
      }
      return copy
    }
  }

  /// The workout as a new template: its exercises in order, each with as
  /// many sets as it had working sets (at least 1) and 8–12 reps. The
  /// workout then belongs to it. Returns the template's id.
  @discardableResult
  public func saveWorkoutAsTemplate(sessionId: String, name: String, now: Date = Date()) throws -> String {
    let userId = userId
    return try writer.write { db in
      let plan = try Readouts.workoutPlan(db, sessionId: sessionId)
      let template = try Self.createTemplate(db, userId: userId, name: name, now: now)
      for (exerciseId, sets) in plan {
        try Self.addToTemplate(
          db, userId: userId, template, exerciseId: exerciseId,
          numbers: TemplateNumbers(targetSets: min(20, max(1, sets)), repLow: 8, repHigh: 12), now: now)
      }
      try Self.setSessionTemplate(db, sessionId: sessionId, templateId: template, now: now)
      return template
    }
  }

  /// A workout's exercise change: a new exercise made in the picker
  /// (`made`), the workout's list, its sets (as `saveSessionSets`) and the
  /// template's row with "… and update template".
  public func changeSessionExercises(
    sessionId: String, exerciseIds: [String], sets: [SetInput], refused: Set<String> = [], seen: WatchSeen? = nil,
    made: NewExercise? = nil, template: TemplateChange? = nil, now: Date = Date()
  ) throws {
    if let made { try TrainChecks.check(made) }
    let userId = userId
    try writer.write { db in
      // First, so its sets have an exercise to belong to.
      if let made { try Self.insertExercise(db, made, userId: userId, now: now) }
      try Self.setSessionExercises(db, sessionId: sessionId, exerciseIds: exerciseIds, now: now)
      try Self.saveSessionSets(
        db, userId: userId, sessionId: sessionId, sets: sets, refused: refused, finishedAt: nil, seen: seen, now: now)
      if let t = template {
        try Self.changeTemplateExercise(db, userId: userId, templateId: t.templateId, from: t.from, to: t.to, now: now)
      }
    }
  }
}

// MARK: - Supplements, ingredients and nights

extension LocalDatabase {
  /// A supplement or medicine's Save: the item, its switches when changed,
  /// and its list and How often when the card shows them.
  public func saveSupplement(
    _ input: IntakeProductInput, fixPast: Bool = true, switches: SupplementSwitchesInput?, lists: SupplementLists?,
    now: Date = Date()
  ) throws {
    let a = try Self.checked(input)
    if let switches { try Self.check(switches) }
    let userId = userId
    try writer.write { db in
      try Self.saveIntakeProduct(db, userId: userId, a, fixPast: fixPast, now: now)
      try Self.saveRest(db, userId: userId, .product(a.id), switches: switches, lists: lists, now: now)
    }
  }

  /// A supplement with calories: the same, the item a food.
  public func saveSupplement(
    _ input: SubstanceFoodInput, fixPast: Bool = true, switches: SupplementSwitchesInput?, lists: SupplementLists?,
    now: Date = Date()
  ) throws {
    let args = try Self.checked(input)
    if let switches { try Self.check(switches) }
    let userId = userId
    try writer.write { db in
      try Self.saveSubstanceFood(db, userId: userId, args, fixPast: fixPast, now: now)
      try Self.saveRest(db, userId: userId, .food(args.id), switches: switches, lists: lists, now: now)
    }
  }

  /// Food's ingredient form: the ingredient (new with `id` nil) and, with
  /// Supplement on, its switches. Returns its id.
  @discardableResult
  public func saveIngredient(
    id: String?, label: FoodLabel, fixPast: Bool = true, switches: SupplementSwitchesInput?, now: Date = Date()
  ) throws -> String {
    let food = try FoodChecks.label(label)
    if let switches { try Self.check(switches) }
    let id = id ?? UUID().uuidString.lowercased()
    let userId = userId
    try writer.write { db in
      try Self.saveFood(db, userId: userId, id: id, food: food, fromLibrary: false, fixPast: fixPast, now: now)
      try Self.saveRest(db, userId: userId, .food(id), switches: switches, lists: nil, now: now)
    }
    return id
  }

  /// The switches, then the list, then How often: its schedule is
  /// rewritten only when its value changed, so its days keep counting from
  /// their start.
  private static func saveRest(
    _ db: Database, userId: String, _ ref: ItemRef, switches: SupplementSwitchesInput?, lists: SupplementLists?, now: Date
  ) throws {
    if let switches { try setSupplementSwitches(db, kind: ref.productId != nil ? "product" : "food", id: ref.key, switches) }
    guard let lists else { return }
    try placeSupplement(db, userId: userId, ref, lists.placement, now: now)
    guard lists.onList else { return }
    try setRoutineSchedule(
      db, userId: userId, ref, everyDays: lists.everyDays, startDay: lists.startDay, onlyIfChanged: true, now: now)
  }

  /// Several nights out deleted together (a night summary's Delete).
  public func deleteNights(ids: [String], now: Date = Date()) throws {
    try writer.write { db in
      for id in ids { try Self.deleteNight(db, id: id) }
    }
  }
}
