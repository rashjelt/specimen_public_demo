// Reading the Apple Watch's data (docs/apple-health-plan.md step 3): its
// workouts, VO2 max, breathing rate and wrist temperature, only the
// samples a Watch recorded, saved through HealthData's `storeWatch` and
// counted nowhere yet. One anchored query per type: the first one reaches
// 180 days back, later ones bring only what was added or deleted since.
import Foundation
import HealthCore
import HealthData
import HealthKit

extension AppleHealth {
  /// The types Specimen reads: the Watch's workouts and three readings.
  nonisolated static var readTypes: Set<HKObjectType> {
    Set([HKObjectType.workoutType()] + WatchType.readings.map(\.objectType))
  }

  /// One anchored type: its key in the phone's meta and its HealthKit type.
  enum WatchType: CaseIterable {
    case workout
    case reading(WatchReadingKind)

    static var allCases: [WatchType] { [.workout] + readings }
    static var readings: [WatchType] { WatchReadingKind.allCases.map { .reading($0) } }

    var key: String {
      switch self {
      case .workout: "workout"
      case .reading(let kind): kind.rawValue
      }
    }

    var sampleType: HKSampleType {
      switch self {
      case .workout: HKObjectType.workoutType()
      case .reading(.vo2Max): HKQuantityType(.vo2Max)
      case .reading(.breathingRate): HKQuantityType(.respiratoryRate)
      case .reading(.wristTemperature): HKQuantityType(.appleSleepingWristTemperature)
      }
    }

    var objectType: HKObjectType { sampleType }

    /// Specimen's unit for a reading (ml/kg/min, breaths/min, °C).
    static func unit(_ kind: WatchReadingKind) -> HKUnit {
      switch kind {
      case .vo2Max: HKUnit(from: "ml/kg*min")
      case .breathingRate: .count().unitDivided(by: .minute())
      case .wristTemperature: .degreeCelsius()
      }
    }
  }

  /// One pass over every type. Returns the newest Watch sample saved, nil
  /// when nothing new came. Each type's anchor moves on only after its rows
  /// are saved.
  nonisolated static func importWatch(store: HKHealthStore, database: LocalDatabase) async throws -> WatchLatest? {
    let from = try database.watchImportFrom()
    let predicate = HKQuery.predicateForSamples(withStart: from, end: nil)
    var latest: WatchLatest?
    for type in WatchType.allCases {
      let anchor = try database.watchAnchor(type.key).flatMap {
        try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0)
      }
      let query = HKAnchoredObjectQueryDescriptor(
        predicates: [.sample(type: type.sampleType, predicate: predicate)], anchor: anchor)
      let result = try await query.result(for: store)
      let added = result.addedSamples.sorted { $0.startDate > $1.startDate }
      var workouts: [WatchWorkoutRow] = []
      var readings: [WatchReadingRow] = []
      for sample in added {
        switch type {
        case .workout:
          guard let w = sample as? HKWorkout, let row = WatchImport.row(workoutSample(w)) else { continue }
          workouts.append(row)
        case .reading(let kind):
          guard let q = sample as? HKQuantitySample, let row = WatchImport.row(readingSample(q, kind)) else { continue }
          readings.append(row)
        }
        if WatchImport.isWatch(model: sample.device?.model), latest.map({ $0.at < sample.endDate }) ?? true {
          latest = WatchLatest(at: sample.endDate, hardware: sample.device?.hardwareVersion)
        }
      }
      let deleted = try database.watchSavedIds(among: result.deletedObjects.map(\.uuid.uuidString))
      if !workouts.isEmpty || !readings.isEmpty || !deleted.isEmpty {
        try database.storeWatch(workouts: workouts, readings: readings, deleted: deleted)
      }
      try database.setWatchAnchor(
        type.key, try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true))
    }
    if let latest { try database.noteWatchLatest(latest) }
    return latest
  }

  nonisolated static func workoutSample(_ w: HKWorkout) -> WatchWorkoutSample {
    let perMinute = HKUnit.count().unitDivided(by: .minute())
    let hr = w.statistics(for: HKQuantityType(.heartRate))
    let distance = [HKQuantityTypeIdentifier.distanceWalkingRunning, .distanceCycling, .distanceSwimming]
      .lazy.compactMap { w.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }.first
    return WatchWorkoutSample(
      id: w.uuid.uuidString, activity: activityName(w.workoutActivityType), start: w.startDate, end: w.endDate,
      durationS: w.duration, distanceM: distance,
      activeKcal: w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
      avgHr: hr?.averageQuantity()?.doubleValue(for: perMinute), maxHr: hr?.maximumQuantity()?.doubleValue(for: perMinute),
      model: w.device?.model, hardware: w.device?.hardwareVersion)
  }

  nonisolated static func readingSample(_ q: HKQuantitySample, _ kind: WatchReadingKind) -> WatchReadingSample {
    WatchReadingSample(
      id: q.uuid.uuidString, kind: kind, start: q.startDate, end: q.endDate,
      value: q.quantity.doubleValue(for: WatchType.unit(kind)), model: q.device?.model, hardware: q.device?.hardwareVersion)
  }

  /// The activity's name as the Workout app shows it; WatchImport.classify
  /// turns it into Specimen's kind, as the ingest API did with the same names.
  nonisolated static func activityName(_ type: HKWorkoutActivityType) -> String {
    switch type {
    case .traditionalStrengthTraining: "Traditional Strength Training"
    case .functionalStrengthTraining: "Functional Strength Training"
    case .coreTraining: "Core Training"
    case .highIntensityIntervalTraining: "High Intensity Interval Training"
    case .running: "Running"
    case .walking: "Walking"
    case .hiking: "Hiking"
    case .cycling: "Cycling"
    case .handCycling: "Hand Cycling"
    case .swimming: "Swimming"
    case .rowing: "Rowing"
    case .elliptical: "Elliptical"
    case .stairClimbing: "Stair Stepper"
    case .stairs: "Stairs"
    case .yoga: "Yoga"
    case .pilates: "Pilates"
    case .flexibility: "Flexibility"
    case .cooldown: "Cooldown"
    case .mixedCardio: "Mixed Cardio"
    case .crossTraining: "Cross Training"
    case .dance, .cardioDance, .socialDance: "Dance"
    case .jumpRope: "Jump Rope"
    case .boxing: "Boxing"
    case .kickboxing: "Kickboxing"
    case .martialArts: "Martial Arts"
    case .climbing: "Climbing"
    case .tennis: "Tennis"
    case .tableTennis: "Table Tennis"
    case .badminton: "Badminton"
    case .squash: "Squash"
    case .pickleball: "Pickleball"
    case .soccer: "Soccer"
    case .basketball: "Basketball"
    case .volleyball: "Volleyball"
    case .hockey: "Hockey"
    case .golf: "Golf"
    case .crossCountrySkiing: "Cross Country Skiing"
    case .downhillSkiing: "Downhill Skiing"
    case .snowboarding: "Snowboarding"
    case .skatingSports: "Skating"
    case .paddleSports: "Paddling"
    case .mindAndBody: "Mind and Body"
    case .preparationAndRecovery: "Preparation and Recovery"
    default: "Other"
    }
  }
}
