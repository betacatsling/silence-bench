// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Folio",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "FSRS", path: "Vendor/FSRS", swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(name: "Folio", dependencies: ["FSRS"]),
    .testTarget(name: "FolioTests", dependencies: ["Folio", "FSRS"]),
  ],
  swiftLanguageModes: [.v6]
)
