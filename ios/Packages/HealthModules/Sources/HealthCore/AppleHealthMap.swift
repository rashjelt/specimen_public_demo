// What Specimen writes to Apple Health (docs/apple-health-plan.md step 1): a
// blood pressure reading, a food log or a Substances caffeine or supplement
// entry as the samples Apple Health keeps, and which ones changed since the
// last write. Pure logic: HealthKit's names are their raw strings here, the
// AppleHealth target turns them into types. Amounts are the logged ones
// summed and converted to Apple Health's unit, never rounded.
import Foundation

/// One Apple Health sample: a type (HKQuantityTypeIdentifier raw value),
/// the amount in `unit` (an HKUnit string) and the sync identifier that
/// lets a later write replace it.
public struct AppleHealthSample: Sendable, Equatable, Hashable {
  public let type: String
  public let value: Double
  public let unit: String
  public let syncId: String

  public init(type: String, value: Double, unit: String, syncId: String) {
    self.type = type
    self.value = value
    self.unit = unit
    self.syncId = syncId
  }
}

/// One logged thing as it goes to Apple Health.
public struct AppleHealthRecord: Sendable, Equatable {
  public enum Kind: String, Sendable {
    case bloodPressure = "bp"
    case food
    case intake
  }

  public let kind: Kind
  /// The row's id in Specimen.
  public let id: String
  public let at: Date
  /// The row's last change (ms), the floor of the sync version.
  public let updatedMs: Int64
  public let samples: [AppleHealthSample]
  /// The meal's or product's name (HKMetadataKeyFoodType).
  public let foodName: String?

  public init(kind: Kind, id: String, at: Date, updatedMs: Int64, samples: [AppleHealthSample], foodName: String? = nil) {
    self.kind = kind
    self.id = id
    self.at = at
    self.updatedMs = updatedMs
    self.samples = samples
    self.foodName = foodName
  }

  /// The ledger's key: kind and id.
  public var key: String { "\(kind.rawValue):\(id)" }

  /// Blood pressure's systolic and diastolic go in one correlation with
  /// this sync identifier.
  public var correlationSyncId: String? { kind == .bloodPressure ? AppleHealthMap.syncId(kind, id, "correlation") : nil }

  /// Everything Apple Health holds for this record, by sync identifier.
  public var written: [String: String] {
    var out = Dictionary(samples.map { ($0.syncId, $0.type) }, uniquingKeysWith: { a, _ in a })
    if let c = correlationSyncId { out[c] = AppleHealthMap.bloodPressureCorrelation }
    return out
  }

  /// What was written, as text: the same text means nothing to send. The
  /// amounts in full (Double's shortest exact form), so any change counts.
  public var fingerprint: String {
    let parts = samples.sorted { $0.syncId < $1.syncId }.map { "\($0.syncId)=\($0.value)\($0.unit)" }
    let ms = epochMs(at)
    return ([String(Int64(ms)), foodName ?? ""] + parts).joined(separator: "|")
  }
}

public enum AppleHealthMap {
  /// An Apple Health quantity type and the units between Specimen and it.
  public struct Target: Sendable, Equatable {
    /// HKQuantityTypeIdentifier raw value.
    public let type: String
    /// The unit Specimen's amount is converted to first (a catalogue unit).
    public let unit: String
    /// The same unit as HKUnit spells it.
    public let hkUnit: String
  }

  static func t(_ name: String, _ unit: String) -> Target {
    Target(type: "HKQuantityTypeIdentifier\(name)", unit: unit, hkUnit: unit == "µg" ? "mcg" : unit)
  }

  public static let systolic = "HKQuantityTypeIdentifierBloodPressureSystolic"
  public static let diastolic = "HKQuantityTypeIdentifierBloodPressureDiastolic"
  public static let heartRate = "HKQuantityTypeIdentifierHeartRate"
  public static let bloodPressureCorrelation = "HKCorrelationTypeIdentifierBloodPressure"
  public static let mmHg = "mmHg"
  public static let perMinute = "count/min"

  /// The main label values.
  public static let macros: [MacroKey: Target] = [
    .kcal: t("DietaryEnergyConsumed", "kcal"), .protein: t("DietaryProtein", "g"), .carbs: t("DietaryCarbohydrates", "g"),
    .fat: t("DietaryFatTotal", "g"), .fiber: t("DietaryFiber", "g"),
  ]

  /// Each catalogue nutrient (`Micros.defs`) that Apple Health has a type
  /// for. Left out, with no type: trans fat, starch, salt (sodium is
  /// written), fluoride, omega-3, nicotine and every nutrient outside the
  /// catalogue.
  public static let micros: [String: Target] = [
    "saturated_fat": t("DietaryFatSaturated", "g"), "mufa": t("DietaryFatMonounsaturated", "g"),
    "pufa": t("DietaryFatPolyunsaturated", "g"), "sugars": t("DietarySugar", "g"), "sodium": t("DietarySodium", "mg"),
    "vitamin_a": t("DietaryVitaminA", "µg"), "vitamin_d": t("DietaryVitaminD", "µg"), "vitamin_e": t("DietaryVitaminE", "mg"),
    "vitamin_k": t("DietaryVitaminK", "µg"), "vitamin_c": t("DietaryVitaminC", "mg"), "thiamin": t("DietaryThiamin", "mg"),
    "riboflavin": t("DietaryRiboflavin", "mg"), "niacin": t("DietaryNiacin", "mg"),
    "pantothenic_acid": t("DietaryPantothenicAcid", "mg"), "vitamin_b6": t("DietaryVitaminB6", "mg"),
    "biotin": t("DietaryBiotin", "µg"), "folate": t("DietaryFolate", "µg"), "vitamin_b12": t("DietaryVitaminB12", "µg"),
    "potassium": t("DietaryPotassium", "mg"), "chloride": t("DietaryChloride", "mg"), "calcium": t("DietaryCalcium", "mg"),
    "phosphorus": t("DietaryPhosphorus", "mg"), "magnesium": t("DietaryMagnesium", "mg"), "iron": t("DietaryIron", "mg"),
    "zinc": t("DietaryZinc", "mg"), "copper": t("DietaryCopper", "mg"), "manganese": t("DietaryManganese", "mg"),
    "selenium": t("DietarySelenium", "µg"), "chromium": t("DietaryChromium", "µg"),
    "molybdenum": t("DietaryMolybdenum", "µg"), "iodine": t("DietaryIodine", "µg"),
    "cholesterol": t("DietaryCholesterol", "mg"), "caffeine": t("DietaryCaffeine", "mg"),
  ]

  /// Every type Specimen writes, for the permission request.
  public static var allTypes: [String] {
    Array(Set([systolic, diastolic, heartRate] + macros.values.map(\.type) + micros.values.map(\.type))).sorted()
  }

  /// "keho.food.<id>.DietaryProtein" (the old name kept: a new prefix would
  /// orphan the samples already written): unique per record and type, the same
  /// on every phone, so a resend replaces instead of adding.
  public static func syncId(_ kind: AppleHealthRecord.Kind, _ id: String, _ part: String) -> String {
    "keho.\(kind.rawValue).\(id).\(part.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: ""))"
  }

  // MARK: - Records

  /// A reading: systolic and diastolic (a correlation), the pulse as a
  /// heart rate at the same moment.
  public static func bloodPressure(
    id: String, at: Date, updatedMs: Int64, systolic: Int, diastolic: Int, pulse: Int?
  ) -> AppleHealthRecord {
    var samples = [
      AppleHealthSample(type: Self.systolic, value: Double(systolic), unit: mmHg, syncId: syncId(.bloodPressure, id, Self.systolic)),
      AppleHealthSample(type: Self.diastolic, value: Double(diastolic), unit: mmHg, syncId: syncId(.bloodPressure, id, Self.diastolic)),
    ]
    if let pulse {
      samples.append(
        AppleHealthSample(type: heartRate, value: Double(pulse), unit: perMinute, syncId: syncId(.bloodPressure, id, heartRate)))
    }
    return AppleHealthRecord(kind: .bloodPressure, id: id, at: at, updatedMs: updatedMs, samples: samples)
  }

  /// One logged item: the amount (g or ml) and its label per 100.
  public struct Item: Sendable, Equatable {
    public let grams: Double
    public let per100: Per100
    public let micros100: [Micro]
    public init(grams: Double, per100: Per100, micros100: [Micro]) {
      self.grams = grams
      self.per100 = per100
      self.micros100 = micros100
    }
  }

  /// A food log: its items' amounts summed per type. Zeros are left out
  /// (nothing to write), so is a nutrient whose unit can't be converted.
  public static func food(id: String, name: String, at: Date, updatedMs: Int64, items: [Item]) -> AppleHealthRecord {
    let macros = Nutrition.sumMacros(items.map { Nutrition.itemMacros($0.per100, grams: $0.grams) })
    var totals: [String: (target: Target, value: Double)] = [:]
    func add(_ target: Target, _ value: Double?) {
      guard let value, value.isFinite, value > 0 else { return }
      totals[target.type, default: (target, 0)].value += value
    }
    add(Self.macros[.kcal]!, macros.kcal)
    add(Self.macros[.protein]!, macros.protein)
    add(Self.macros[.carbs]!, macros.carbs)
    add(Self.macros[.fat]!, macros.fat)
    add(Self.macros[.fiber]!, macros.fiber)
    for item in items {
      for m in Micros.scale(item.micros100, item.grams) {
        if let (target, value) = micro(m) { add(target, value) }
      }
    }
    return AppleHealthRecord(
      kind: .food, id: id, at: at, updatedMs: updatedMs, samples: samples(.food, id, totals), foodName: name)
  }

  /// A Substances entry (caffeine or a supplement): its content per unit
  /// times the dose, as the Food tab counts it (`Intake.amount`).
  public static func intake(id: String, name: String, at: Date, updatedMs: Int64, dose: Double, content: [Micro])
    -> AppleHealthRecord
  {
    var totals: [String: (target: Target, value: Double)] = [:]
    for m in content {
      let scaled = Micro(key: m.key, name: m.name, unit: m.unit, amount: m.amount * dose)
      guard let (target, value) = micro(scaled), value.isFinite, value > 0 else { continue }
      totals[target.type, default: (target, 0)].value += value
    }
    return AppleHealthRecord(
      kind: .intake, id: id, at: at, updatedMs: updatedMs, samples: samples(.intake, id, totals), foodName: name)
  }

  /// A nutrient in its Apple Health type and unit; nil when it has none.
  public static func micro(_ m: Micro) -> (Target, Double)? {
    guard let target = micros[m.key], let value = Micros.convert(m.amount, from: m.unit, to: target.unit, key: m.key) else {
      return nil
    }
    return (target, value)
  }

  private static func samples(
    _ kind: AppleHealthRecord.Kind, _ id: String, _ totals: [String: (target: Target, value: Double)]
  ) -> [AppleHealthSample] {
    totals.values.sorted { $0.target.type < $1.target.type }.map {
      AppleHealthSample(type: $0.target.type, value: $0.value, unit: $0.target.hkUnit, syncId: syncId(kind, id, $0.target.type))
    }
  }
}
