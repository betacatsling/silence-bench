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

  @MainActor func testReversalPreservesTheInFlightAnimationUntilCommit() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let layer = CALayer()
    let other = CABasicAnimation(keyPath: "opacity")
    other.duration = 2
    layer.add(other, forKey: "unrelated")
    Motion.pane.slide(layer, from: 222, to: 0, on: screen, animated: true)
    Motion.pane.slide(layer, from: 0, to: 222, on: screen, animated: true)
    let slides = (layer.animationKeys() ?? []).compactMap { key in
      (layer.animation(forKey: key) as? CAAnimationGroup)?.animations?.first as? CABasicAnimation
    }
    XCTAssertEqual(slides.count, 2)
    XCTAssertTrue(slides.allSatisfy { $0.isAdditive && $0.keyPath == "transform.translation.x" })
    XCTAssertEqual(slides.compactMap { $0.fromValue as? CGFloat }.sorted(), [-222, 222])
    Motion.pane.slide(layer, from: 222, to: 0, on: screen, animated: false)
    XCTAssertEqual(layer.animationKeys(), ["unrelated"])
  }

  @MainActor func testReadingKeepsTheFirstVisibleLineWhenTheWindowWidens() throws {
    _ = NSApplication.shared
    let scroll = ReadingText.ReadingScroll(frame: NSRect(x: 0, y: 0, width: 340, height: 240))
    let view = ReadingText.PassageView(frame: scroll.bounds)
    view.articleID = UUID()
    view.autoresizingMask = [.width]
    view.isVerticallyResizable = true
    view.textContainer?.widthTracksTextView = true
    view.string = String(
      repeating: "The waves carry the little boat back to the sandy shore. ", count: 100)
    scroll.documentView = view
    scroll.layoutSubtreeIfNeeded()
    let manager = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    manager.ensureLayout(for: container)
    scroll.contentView.scroll(to: CGPoint(x: 0, y: 320))
    let top = scroll.contentView.bounds.minY
    XCTAssertGreaterThan(top, 0)
    let glyph = manager.glyphIndex(
      for: CGPoint(x: 0, y: top - view.textContainerOrigin.y + 1), in: container)
    let character = manager.characterIndexForGlyph(at: glyph)
    func offset() -> CGFloat {
      manager.lineFragmentRect(
        forGlyphAt: manager.glyphIndexForCharacter(at: character), effectiveRange: nil
      ).minY
        + view.textContainerOrigin.y - scroll.contentView.bounds.minY
    }
    let original = offset()
    scroll.setFrameSize(NSSize(width: 570, height: 240))
    scroll.layoutSubtreeIfNeeded()
    XCTAssertLessThan(scroll.contentView.bounds.minY, top)
    XCTAssertEqual(offset(), original, accuracy: 1)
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
