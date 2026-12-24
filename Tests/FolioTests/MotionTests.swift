import SwiftUI
import XCTest

@testable import Folio

final class MotionTests: XCTestCase {
  func testReducedMotionBypassesEveryCustomTiming() {
    for motion in [Motion.feedback, .selection, .pane] {
      XCTAssertNil(motion.animation(reduced: true))
      XCTAssertNotNil(motion.animation(reduced: false))
    }
    XCTAssertLessThan(Motion.feedback.duration, Motion.selection.duration)
    XCTAssertLessThan(Motion.selection.duration, Motion.pane.duration)
  }

  func testReversalKeepsTheCurrentlyVisiblePosition() {
    // From 246 to 556, reverse while the pane is still drawn at 411.
    let delta = Motion.pane.translation(from: 556, residual: -145, to: 246)
    XCTAssertEqual(246 + delta, 411)
    XCTAssertEqual(Motion.pane.translation(from: 0, residual: 0, to: -246), 246)
    XCTAssertEqual(Motion.feedback.translation(from: 56, residual: 0, to: 56), 0)
  }

  @MainActor func testPinnedTabsFitWithAndWithoutSidebar() {
    _ = NSApplication.shared
    for hidden in [false, true] {
      let bar = ControlBar(avoidsWindowButtons: hidden) {
        if hidden { SidebarToggle(hidden: .constant(true)) }
        ReadingTabs(reading: false) {}
        Spacer(minLength: 0)
        IconAction(symbol: "magnifyingglass", title: "Search") {}
      }
      let size = NSHostingView(rootView: bar).fittingSize
      XCTAssertLessThanOrEqual(size.width, ReadingTabs.minimumListWidth(sidebarHidden: hidden) + 1)
      XCTAssertEqual(size.height, ControlMetrics.barHeight, accuracy: 1)
    }
  }
}
