// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Folio",
  platforms: [.macOS(.v15)],
  targets: [
    .binaryTarget(
      name: "Sparkle",
      url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip",
      checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"
    ),
    .target(name: "FSRS", path: "Vendor/FSRS", swiftSettings: [.swiftLanguageMode(.v5)]),
    .executableTarget(name: "Folio", dependencies: ["FSRS", "Sparkle"]),
    .testTarget(name: "FolioTests", dependencies: ["Folio", "FSRS"]),
  ],
  swiftLanguageModes: [.v6]
)
