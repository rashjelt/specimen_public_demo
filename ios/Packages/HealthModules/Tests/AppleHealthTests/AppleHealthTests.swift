// Apple Health step 1 against HealthKit itself: every type and unit in
// HealthCore's map is one HealthKit knows, and a reading becomes one
// correlation with the pulse beside it, each with its sync metadata.
import Foundation
import HealthCore
import HealthKit
import Testing

@testable import AppleHealth

@Suite struct AppleHealthKitTests {
  @Test func everyTypeAndUnitIsHealthKits() {
    for type in AppleHealthMap.allTypes {
      let q = HKQuantityType(HKQuantityTypeIdentifier(rawValue: type))
      #expect(q.identifier == type)
    }
    let targets = Array(AppleHealthMap.micros.values) + Array(AppleHealthMap.macros.values)
    for t in targets {
      let q = HKQuantityType(HKQuantityTypeIdentifier(rawValue: t.type))
      #expect(q.is(compatibleWith: HKUnit(from: t.hkUnit)), "\(t.type) in \(t.hkUnit)")
    }
    #expect(HKQuantityType(.bloodPressureSystolic).is(compatibleWith: HKUnit(from: AppleHealthMap.mmHg)))
    #expect(HKQuantityType(.heartRate).is(compatibleWith: HKUnit(from: AppleHealthMap.perMinute)))
  }

  @Test func aReadingIsACorrelationWithSyncMetadata() throws {
    let at = Date(timeIntervalSince1970: 1_794_000_000)
    let r = AppleHealthMap.bloodPressure(id: "b1", at: at, updatedMs: 42, systolic: 121, diastolic: 79, pulse: 61)
    let objects = AppleHealth.objects(r, version: 43)
    #expect(objects.count == 2)
    let correlation = try #require(objects.first as? HKCorrelation)
    #expect(correlation.objects.count == 2)
    #expect(correlation.metadata?[HKMetadataKeySyncIdentifier] as? String == "keho.bp.b1.correlation")
    #expect((correlation.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.int64Value == 43)
    let pulse = try #require(objects.last as? HKQuantitySample)
    #expect(pulse.quantityType == HKQuantityType(.heartRate))
    #expect(pulse.quantity.doubleValue(for: HKUnit(from: "count/min")) == 61)
    #expect(pulse.startDate == at)
  }

  @Test func foodSamplesCarryTheMealsName() throws {
    let r = AppleHealthMap.food(
      id: "e1", name: "Porridge", at: Date(), updatedMs: 1,
      items: [.init(grams: 80, per100: Per100(kcal: 370, protein: 13, carbs: 60, fat: 7, fiber: nil), micros100: [])])
    let objects = AppleHealth.objects(r, version: 1)
    #expect(objects.count == 4)
    #expect(objects.allSatisfy { $0.metadata?[HKMetadataKeyFoodType] as? String == "Porridge" })
    let kcal = try #require(objects.compactMap { $0 as? HKQuantitySample }.first { $0.quantityType == HKQuantityType(.dietaryEnergyConsumed) })
    #expect(kcal.quantity.doubleValue(for: .kilocalorie()) == 370 * (80.0 / 100))
  }
}
