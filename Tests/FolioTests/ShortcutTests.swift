import SwiftUI
import XCTest

@testable import Folio

final class ShortcutTests: XCTestCase {
  func testReviewKeysOnlyWorkOnTheirSideOfTheCard() {
    let keys = Shortcuts()
    let space = KeyboardShortcut(.space, modifiers: [])
    let left = KeyboardShortcut(.leftArrow, modifiers: [])
    let right = KeyboardShortcut(.rightArrow, modifiers: [])
    XCTAssertEqual(keys.studyAction(for: space, revealed: false), .reveal)
    XCTAssertNil(keys.studyAction(for: space, revealed: true))
    XCTAssertNil(keys.studyAction(for: left, revealed: false))
    XCTAssertNil(keys.studyAction(for: right, revealed: false))
    XCTAssertEqual(keys.studyAction(for: left, revealed: true), .missed)
    XCTAssertEqual(keys.studyAction(for: right, revealed: true), .known)
    XCTAssertNil(keys.studyAction(for: .init("1", modifiers: []), revealed: true))
    XCTAssertNil(keys.studyAction(for: .init("2", modifiers: []), revealed: true))
    XCTAssertNil(keys.studyAction(for: .init(.leftArrow, modifiers: .shift), revealed: true))
  }

  func testDefaultsAreDistinctAndAllActionsAreEditable() throws {
    var keys = Shortcuts()
    let actions = ShortcutAction.review + ShortcutAction.word + ShortcutAction.navigation
    XCTAssertEqual(actions, ShortcutAction.allCases)
    XCTAssertEqual(Set(actions.map(\.defaultKey)).count, actions.count)
    for action in actions {
      try keys.assign(nil, to: action)
      XCTAssertNil(keys[action])
      try keys.assign(action.defaultKey, to: action)
      XCTAssertEqual(keys[action], action.defaultKey)
    }
    XCTAssertFalse(keys.customized)
  }

  func testConflictsAreRejectedWithoutChangingTheBinding() throws {
    var keys = Shortcuts()
    for conflict in [
      keys[.missed], keys[.reveal], keys[.copyWord], .init("c"), .init("q"), .init(","),
    ] {
      XCTAssertThrowsError(try keys.assign(conflict, to: .known))
    }
    XCTAssertEqual(keys[.known], ShortcutAction.known.defaultKey)
    XCTAssertThrowsError(try keys.assign(.init("f", modifiers: []), to: .search))
    try keys.assign(nil, to: .missed)
    try keys.assign(.init(.leftArrow, modifiers: []), to: .known)
    XCTAssertThrowsError(try keys.assign(ShortcutAction.missed.defaultKey, to: .missed))
    XCTAssertNil(keys[.missed])
  }

  func testWordKeysDoNotStealTypingOrRunTwice() throws {
    var keys = Shortcuts()
    let original = KeyboardShortcut("d")
    XCTAssertEqual(keys.menuKey(.addToNotebook), original)
    XCTAssertNil(keys.studyAction(for: original, revealed: false))
    let single = KeyboardShortcut("b", modifiers: [])
    try keys.assign(single, to: .addToNotebook)
    XCTAssertNil(keys.menuKey(.addToNotebook))
    XCTAssertEqual(keys.studyAction(for: single, revealed: true), .addToNotebook)
    XCTAssertEqual(keys.studyAction(for: single, revealed: false), .addToNotebook)
    XCTAssertEqual(keys[.addToNotebook], single)
    XCTAssertNil(keys.studyAction(for: original, revealed: true))
  }

  func testRestoreAfterRelaunchAndReset() throws {
    let suite = "FolioTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var keys = Shortcuts.load(from: defaults)
    let custom = KeyboardShortcut(.downArrow, modifiers: [.option, .shift])
    let search = KeyboardShortcut("j", modifiers: [.shift, .command])
    try keys.assign(custom, to: .known)
    try keys.assign(nil, to: .reveal)
    try keys.assign(search, to: .search)
    keys.save(to: defaults)
    let saved = Shortcuts.load(from: defaults)
    XCTAssertNil(saved[.reveal])
    XCTAssertEqual(saved.studyAction(for: custom, revealed: true), .known)
    XCTAssertNil(saved.studyAction(for: ShortcutAction.known.defaultKey, revealed: true))
    XCTAssertEqual(saved.menuKey(.search), search)
    XCTAssertEqual(saved[.known]?.displayName, "⌥⇧↓")
    Shortcuts().save(to: defaults)
    XCTAssertFalse(Shortcuts.load(from: defaults).customized)
  }

  func testArrowEventsIgnoreExtraDeviceFlags() throws {
    let arrow = String(KeyEquivalent.leftArrow.character)
    let event = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad, .capsLock],
        timestamp: 0, windowNumber: 0, context: nil, characters: arrow,
        charactersIgnoringModifiers: arrow, isARepeat: false, keyCode: 123))
    XCTAssertEqual(KeyboardShortcut(event: event), ShortcutAction.missed.defaultKey)
  }
}
