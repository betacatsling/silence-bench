import SwiftUI
import XCTest

@testable import Folio

final class AppSettingsTests: XCTestCase {
  private let suite = "FolioTests.settings." + UUID().uuidString

  override func tearDown() {
    UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    super.tearDown()
  }

  @MainActor func testExistingPreferencesAndChangesAcrossRelaunch() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defaults.set("zh", forKey: "uiLanguage")
    defaults.set("dark", forKey: "appearance")
    defaults.set(0.33, forKey: "glassLevel")
    defaults.set(false, forKey: "showExample")
    defaults.set("GB", forKey: "accentCode")
    defaults.set(1.1, forKey: "voiceRate")
    let settings = AppSettings(defaults: defaults, customDictionaries: [])
    XCTAssertEqual(settings.uiLocale.language.languageCode, .chinese)
    XCTAssertEqual(settings.uiLocale.language.script?.identifier, "Hans")
    XCTAssertEqual(settings.uiLocale.region?.identifier, "CN")
    XCTAssertEqual(settings.colorScheme, .dark)
    XCTAssertEqual(settings.glassLevel, 0.33)
    XCTAssertFalse(settings.showExample)
    XCTAssertEqual(settings.accentCode, "GB")
    XCTAssertEqual(settings.speed, 1.1)

    settings.settingsTab = .shortcuts
    settings.uiLanguage = "en"
    settings.appearance = .light
    settings.glassLevel = 0
    settings.showExample = true
    settings.accentCode = "US"
    settings.speed = 0.8
    try settings.shortcuts.assign(nil, to: .reveal)
    let copy = AppSettings(defaults: defaults, customDictionaries: [])
    XCTAssertEqual(copy.settingsTab, .general)
    XCTAssertEqual(copy.uiLocale.language.languageCode, .english)
    XCTAssertEqual(copy.uiLocale.region?.identifier, "US")
    XCTAssertEqual(copy.colorScheme, .light)
    XCTAssertEqual(copy.glassLevel, 0)
    XCTAssertTrue(copy.showExample)
    XCTAssertEqual(copy.accentCode, "US")
    XCTAssertEqual(copy.speed, 0.8)
    XCTAssertNil(copy.shortcuts[.reveal])
    copy.shortcuts = Shortcuts()
    XCTAssertFalse(Shortcuts.load(from: defaults).customized)
  }

  @MainActor func testDictionaryOrderStaysStableAfterImportAndReorder() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let settings = AppSettings(defaults: defaults, customDictionaries: [])
    XCTAssertNil(defaults.object(forKey: DictionaryOrder.key))
    settings.addDictionary("A")
    settings.addDictionary("B")
    settings.addDictionary("A")
    XCTAssertEqual(settings.dictionaries, ["A", Reference.system, Reference.wordnet, "B"])
    settings.moveDictionaries(from: IndexSet(integer: 3), to: 1)
    let copy = AppSettings(defaults: defaults, customDictionaries: ["A", "B"])
    XCTAssertEqual(copy.dictionaries, ["A", "B", Reference.system, Reference.wordnet])

    defaults.set([Reference.wordnet, Reference.system], forKey: DictionaryOrder.key)
    let manual = AppSettings(defaults: defaults, customDictionaries: [])
    manual.addDictionary("C")
    XCTAssertEqual(manual.dictionaries, [Reference.wordnet, Reference.system, "C"])
  }

  @MainActor func testFallbacksDoNotRewriteUnknownValuesAtLaunch() throws {
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defaults.set(10, forKey: "voiceRate")
    defaults.set(2.5, forKey: "glassLevel")
    defaults.set("unexpected", forKey: "appearance")
    let settings = AppSettings(defaults: defaults, customDictionaries: [])
    XCTAssertEqual(settings.speed, 1)
    XCTAssertEqual(settings.glassLevel, 1)
    XCTAssertTrue(settings.showExample)
    XCTAssertNil(settings.colorScheme)
    XCTAssertEqual(defaults.string(forKey: "appearance"), "unexpected")
    XCTAssertEqual(defaults.double(forKey: "glassLevel"), 2.5)
    XCTAssertEqual(defaults.double(forKey: "voiceRate"), 10)
  }
}
