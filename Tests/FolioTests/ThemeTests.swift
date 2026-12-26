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

  @MainActor private func settings(resources: URL? = nil) -> AppSettings {
    AppSettings(
      defaults: UserDefaults(suiteName: suite)!, customDictionaries: [], folder: folder,
      resources: resources)
  }

  @MainActor func testFreshInstallOffersAllBundledThemesWithoutWritingUserFiles() throws {
    let resources = URL(fileURLWithPath: "Resources", isDirectory: true)
    let first = settings(resources: resources)
    XCTAssertEqual(first.theme, .classic)
    XCTAssertEqual(first.installedThemes, [.ember, .lily, .rosefall, .crayon])
    XCTAssertNil(first.backgroundImage)
    for theme in first.installedThemes {
      let image = try XCTUnwrap(first.themeIllustrations[theme])
      XCTAssertNotNil(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
      first.theme = theme
      XCTAssertEqual(settings(resources: resources).theme, theme)
    }
    XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
  }

  @MainActor func testLocalArtworkOverridesOnlyValidFilesAndCustomImageStillWins() throws {
    let resources = URL(fileURLWithPath: "Resources", isDirectory: true)
    let original = settings(resources: resources)
    original.theme = .lily
    try installImages(["Ember", "Custom"])
    try Data("bad".utf8).write(to: folder.appending(path: "Themes/Lily.png"))
    let restored = settings(resources: resources)
    XCTAssertEqual(restored.theme, .lily)
    XCTAssertEqual(restored.installedThemes, [.ember, .lily, .rosefall, .crayon])
    XCTAssertEqual(restored.themeIllustrations[.ember]?.size, NSSize(width: 6, height: 8))
    XCTAssertEqual(restored.themeIllustrations[.lily]?.size, original.themeIllustrations[.lily]?.size)
    var values = EnvironmentValues()
    values.benchTheme = restored.theme
    values.themeIllustrations = restored.themeIllustrations
    values.customBackdrop = try XCTUnwrap(restored.backgroundImage)
    XCTAssertTrue(values.paperImage === restored.backgroundImage)
    values.customBackdrop = nil
    XCTAssertTrue(values.paperImage === restored.themeIllustrations[.lily])
  }

  @MainActor private func installImages(_ names: [String]) throws {
    let directory = folder.appending(path: "Themes")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let bitmap = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 6, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    for name in names {
      try png.write(to: directory.appending(path: name + ".png"))
    }
  }

  @MainActor func testRetiredThemesFallBackToClassicWithLocalIllustrationsInstalled() throws {
    try installImages(["Ember", "Lily", "Rosefall", "Crayon"])
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    for name in ["parchment", "iris", "mist", "vigil", "silk"] {
      defaults.set(name, forKey: "benchTheme")
      XCTAssertEqual(settings().theme, .classic)
    }
    XCTAssertEqual(BenchTheme.allCases, [.classic, .ember, .lily, .rosefall, .crayon])
  }

  @MainActor func testPaletteAndAppearanceAreIndependent() throws {
    try installImages(["Ember"])
    let first = settings()
    XCTAssertEqual(first.theme, .classic)
    XCTAssertEqual(first.backgroundStrength, BenchTheme.defaultStrength)
    first.appearance = .dark
    first.theme = .ember
    first.backgroundStrength = 0
    first.fitBackground = true
    let restored = settings()
    XCTAssertEqual(restored.theme, .ember)
    XCTAssertEqual(restored.colorScheme, .dark)
    XCTAssertEqual(restored.backgroundStrength, 0)
    XCTAssertTrue(restored.fitBackground)
    XCTAssertFalse(restored.useCustomBackground)
    for theme in BenchTheme.allCases {
      XCTAssertNotEqual(theme.ink(.light), theme.ink(.dark))
    }
  }

  @MainActor func testLocalIllustrationsRestoreInOrderAndStaySeparateFromCustomImage() throws {
    let directory = folder.appending(path: "Themes")
    try installImages(["Ember", "Lily", "Rosefall", "Crayon", "Custom"])
    let first = settings()
    XCTAssertEqual(first.installedThemes, [.ember, .lily, .rosefall, .crayon])
    for theme in first.installedThemes {
      first.theme = theme
      XCTAssertEqual(settings().theme, theme)
    }
    var values = EnvironmentValues()
    values.benchTheme = .crayon
    values.themeIllustrations = first.themeIllustrations
    values.customBackdrop = try XCTUnwrap(first.backgroundImage)
    XCTAssertTrue(values.paperImage === first.backgroundImage)
    values.customBackdrop = nil
    XCTAssertTrue(values.paperImage === first.themeIllustrations[.crayon])
    try first.removeBackground()
    XCTAssertEqual(settings().installedThemes, first.installedThemes)
    try FileManager.default.removeItem(at: directory.appending(path: "Crayon.png"))
    try Data("bad".utf8).write(to: directory.appending(path: "Lily.png"))
    let restored = settings()
    XCTAssertEqual(restored.installedThemes, [.ember, .rosefall])
    XCTAssertEqual(restored.theme, .classic)
    XCTAssertEqual(UserDefaults(suiteName: suite)?.string(forKey: "benchTheme"), "crayon")
  }

  @MainActor func testOnlyVisibleRosefallArtworkExtendsIntoTheSidebar() {
    var values = EnvironmentValues()
    values.benchTheme = .rosefall
    XCTAssertFalse(values.fullWindowIllustration)
    let image = NSImage(size: NSSize(width: 3000, height: 1651))
    values.themeIllustrations = [.rosefall: image, .lily: image]
    XCTAssertTrue(values.fullWindowIllustration)
    values.customBackdrop = image
    XCTAssertFalse(values.fullWindowIllustration)
    values.customBackdrop = nil
    values.backgroundStrength = 0
    XCTAssertFalse(values.fullWindowIllustration)
    values.backgroundStrength = 1
    values.benchTheme = .lily
    XCTAssertFalse(values.fullWindowIllustration)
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
    try installImages(["Lily", "Input"])
    let source = folder.appending(path: "Themes/Input.png")
    let first = settings()
    first.theme = .lily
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
    XCTAssertEqual(settings().theme, .lily)
    XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
  }
}
