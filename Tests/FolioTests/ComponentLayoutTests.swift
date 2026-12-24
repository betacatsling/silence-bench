import SwiftUI
import XCTest

@testable import Folio

/// Measure real SwiftUI layouts without opening a window or touching the user library.
final class ComponentLayoutTests: XCTestCase {
  @MainActor private func measure(_ view: some View) -> CGSize {
    _ = NSApplication.shared
    return NSHostingView(rootView: view).fittingSize
  }

  @MainActor func testToolbarKeepsItsHeightAndReservesWindowButtons() {
    let action = IconAction(symbol: "bookmark", title: "Bookmark") {}.controlSurface()
    for level in [0.0, GlassAppearance.defaultLevel, 1.0] {
      let theme = GlassTheme(level: level)
      let regular = measure(ControlBar { action }.modifier(theme))
      let leading = measure(ControlBar(avoidsWindowButtons: true) { action }.modifier(theme))
      XCTAssertEqual(regular.height, ControlMetrics.barHeight, accuracy: 1)
      XCTAssertEqual(regular.height, leading.height, accuracy: 1)
      XCTAssertEqual(
        leading.width - regular.width, ControlMetrics.windowInset - ControlMetrics.inset,
        accuracy: 1)
    }
  }

  @MainActor func testHeadwordWrapsInNarrowInspector() {
    let phrase = "a long phrase that would not fit into the inspector on one line"
    let narrow = measure(Headword(phrase, size: .compact).frame(width: 200))
    let wide = measure(Headword(phrase, size: .compact).frame(width: 540))
    XCTAssertGreaterThan(narrow.height, wide.height)
  }

  @MainActor func testSheetActionsFitCompactEditorWithLongTitle() {
    let buttons = SheetActions(confirmTitle: "Restore and replace", cancel: {}, confirm: {})
    let size = measure(buttons)
    XCTAssertGreaterThanOrEqual(size.height, ControlMetrics.compactHeight)
    XCTAssertLessThanOrEqual(size.width, 360)
  }
}
