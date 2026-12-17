// swift-tools-version: 6.0
// HealthCore (pure logic, no I/O) and HealthData (local database, Supabase),
// used by the App target in ios/HealthApp.xcodeproj (docs/ios-native-plan.md).
// The Watch target (HealthWatch) links HealthCore only. HealthKit code lives
// in AppleHealth (the phone) and the Watch target (its workout recording).
import PackageDescription

let package = Package(
  name: "HealthModules",
  platforms: [
    // Strings: `.v26` needs swift-tools-version 6.2.
    .iOS("26.0"),
    .watchOS("26.0"),
    // Only so `swift test` runs the pure logic on the Mac; the app is iPhone only.
    .macOS(.v15),
  ],
  products: [
    .library(name: "HealthCore", targets: ["HealthCore"]),
    .library(name: "HealthData", targets: ["HealthData"]),
    .library(name: "AppleHealth", targets: ["AppleHealth"]),
  ],
  dependencies: [
    .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0"),
    .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
  ],
  targets: [
    .target(name: "HealthCore"),
    .target(
      name: "HealthData",
      dependencies: [
        "HealthCore",
        .product(name: "Supabase", package: "supabase-swift"),
        .product(name: "GRDB", package: "GRDB.swift"),
      ]
    ),
    // The phone's HealthKit code (docs/apple-health-plan.md, 1a); the Watch's is WorkoutRun.swift.
    .target(name: "AppleHealth", dependencies: ["HealthCore", "HealthData"]),
    .testTarget(name: "HealthCoreTests", dependencies: ["HealthCore"]),
    .testTarget(name: "HealthDataTests", dependencies: ["HealthData"]),
    .testTarget(name: "AppleHealthTests", dependencies: ["AppleHealth"]),
  ]
)
