import SwiftUI
import XCTest

@testable import Folio

final class ThemeTests: XCTestCase {
  private let suite = "FolioTests.themes." + UUID().uuidString
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

  override func tearDown() {
    UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: folder)
    super.tearDown()
  }

  @MainActor private func settings() -> AppSettings {
    AppSettings(defaults: UserDefaults(suiteName: suite)!, customDictionaries: [], folder: folder)
  }

  @MainActor func testPaletteAndAppearanceAreIndependent() {
    let first = settings()
    XCTAssertEqual(first.theme, .classic)
    XCTAssertEqual(first.backgroundStrength, BenchTheme.defaultStrength)
    first.appearance = .dark
    first.theme = .silk
    first.backgroundStrength = 0
    first.fitBackground = true
    let restored = settings()
    XCTAssertEqual(restored.theme, .silk)
    XCTAssertEqual(restored.colorScheme, .dark)
    XCTAssertEqual(restored.backgroundStrength, 0)
    XCTAssertTrue(restored.fitBackground)
    XCTAssertFalse(restored.useCustomBackground)
    for theme in BenchTheme.allCases {
      XCTAssertNotEqual(theme.ink(.light), theme.ink(.dark))
    }
  }

  @MainActor func testInvalidPreferencesAndMissingImageFallBack() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defaults.set("unknown", forKey: "benchTheme")
    defaults.set(42.0, forKey: "backgroundStrength")
    defaults.set(true, forKey: "useCustomBackground")
    let restored = settings()
    XCTAssertEqual(restored.theme, .classic)
    XCTAssertEqual(restored.backgroundStrength, 1)
    XCTAssertFalse(restored.useCustomBackground)
    XCTAssertEqual(defaults.string(forKey: "benchTheme"), "unknown")
  }

  @MainActor func testLocalCopySurvivesSourceRemovalAndInvalidReplacement() async throws {
    let source = folder.appending(path: "input.jpg")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.copyItem(
      at: URL(fileURLWithPath: "Resources/Themes/Mist.jpg"), to: source)
    let first = settings()
    first.theme = .vigil
    try await first.importBackground(source)
    try FileManager.default.removeItem(at: source)
    let restored = settings()
    XCTAssertTrue(restored.useCustomBackground)
    XCTAssertEqual(restored.backgroundImage?.size, first.backgroundImage?.size)
    let url = BackgroundImage(folder: folder).url
    let data = try Data(contentsOf: url)
    try Data("invalid".utf8).write(to: source)
    do {
      try await restored.importBackground(source)
      XCTFail("Expected invalid image to be rejected")
    } catch CocoaError.fileReadCorruptFile {}
    XCTAssertEqual(try Data(contentsOf: url), data)
    restored.useCustomBackground = false
    let paused = settings()
    XCTAssertNotNil(paused.backgroundImage)
    XCTAssertFalse(paused.useCustomBackground)
    try paused.removeBackground()
    XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    XCTAssertNil(settings().backgroundImage)
    XCTAssertEqual(settings().theme, .vigil)
    XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
  }
}
