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

  @MainActor func testSelectionLimitsDisplacementAcrossTwoRefreshes() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let layer = CALayer()
    let distance = (ReadingTabs.width - 6) / 2
    Motion.selection.slide(layer, from: 0, to: distance, on: screen, animated: true, stretch: true)
    let key = try XCTUnwrap(layer.animationKeys()?.first)
    let group = try XCTUnwrap(layer.animation(forKey: key) as? CAAnimationGroup)
    XCTAssertEqual(group.fillMode, .backwards)
    let timing = try XCTUnwrap(group.timingFunction)
    let points = (0...3).map { i -> CGPoint in
      var values = [Float](repeating: 0, count: 2)
      timing.getControlPoint(at: i, values: &values)
      return CGPoint(x: Double(values[0]), y: Double(values[1]))
    }
    // Sample the actual compositor curve, accounting for the time coordinate
    // as well as distance. Include a two-frame gap anywhere in the transition.
    func position(at time: Double) -> Double {
      var low = 0.0
      var high = 1.0
      func cubic(_ t: Double, _ axis: KeyPath<CGPoint, CGFloat>) -> Double {
        let u = 1 - t
        let first = 3 * u * u * t * points[1][keyPath: axis]
        let second = 3 * u * t * t * points[2][keyPath: axis]
        return first + second + t * t * t
      }
      for _ in 0..<20 {
        let t = (low + high) / 2
        if cubic(t, \.x) < time { low = t } else { high = t }
      }
      return distance * cubic(high, \.y)
    }
    let gap = 2 / (60 * group.duration)
    let steps = (0...100).map { i in
      let t = Double(i) / 100
      return position(at: min(1, t + gap)) - position(at: t)
    }
    XCTAssertGreaterThanOrEqual(steps.min()!, 0)
    XCTAssertLessThan(steps.max()!, 16)
    XCTAssertEqual(position(at: 1), distance, accuracy: 0.01)
  }

  @MainActor func testReversalPreservesTheInFlightAnimationUntilCommit() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let layer = CALayer()
    let other = CABasicAnimation(keyPath: "opacity")
    other.duration = 2
    layer.add(other, forKey: "unrelated")
    Motion.pane.slide(layer, from: 222, to: 0, on: screen, animated: true)
    let existing = Set(layer.animationKeys() ?? [])
    let firstKey = try XCTUnwrap(existing.first { $0.hasPrefix("bench.slide.") })
    let initialTiming = try XCTUnwrap(layer.animation(forKey: firstKey)?.timingFunction)
    Motion.pane.slide(layer, from: 0, to: 222, on: screen, animated: true)
    let added = try XCTUnwrap(Set(layer.animationKeys() ?? []).subtracting(existing).first)
    let timing = try XCTUnwrap(layer.animation(forKey: added)?.timingFunction)
    var tangent = [Float](repeating: 0, count: 2)
    timing.getControlPoint(at: 1, values: &tangent)
    XCTAssertEqual(tangent[1], 0, "Reversing must not add an instantaneous velocity")
    for index in 1...2 {
      var initial = [Float](repeating: 0, count: 2)
      initialTiming.getControlPoint(at: index, values: &initial)
      timing.getControlPoint(at: index, values: &tangent)
      XCTAssertEqual(initial, tangent, "Nested toolbar and pane must stay synchronized")
    }
    let slides = (layer.animationKeys() ?? []).compactMap { key in
      (layer.animation(forKey: key) as? CAAnimationGroup)?.animations?.first as? CABasicAnimation
    }
    XCTAssertEqual(slides.count, 2)
    XCTAssertTrue(slides.allSatisfy { $0.isAdditive && $0.keyPath == "transform.translation.x" })
    XCTAssertEqual(slides.compactMap { $0.fromValue as? CGFloat }.sorted(), [-222, 222])
    Motion.pane.slide(layer, from: 222, to: 0, on: screen, animated: false)
    XCTAssertEqual(layer.animationKeys(), ["unrelated"])
  }

  @MainActor func testInspectorSlidesEvenIfReadingModeDoesNotChange() throws {
    _ = NSApplication.shared
    guard NSScreen.main != nil else { throw XCTSkip("Requires a display") }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 920, height: 642),
      styleMask: .borderless, backing: .buffered, defer: false)
    let root = PaneMotion<Color>.Root(content: Color.white, values: EnvironmentValues())
    let host = PaneMotion<Color>.Host(content: root, reveal: false)
    window.contentView = host
    func update(_ inspecting: Bool, x: CGFloat, reduced: Bool = false) {
      host.update(
        reading: true, inspecting: inspecting, sidebarHidden: false,
        destination: x, revealFrom: nil, reduceMotion: reduced)
    }
    func activeSlides() -> Int {
      (host.layer?.animationKeys() ?? []).filter { $0.hasPrefix("bench.slide.") }.count
    }
    update(true, x: 609)
    update(true, x: 610)
    XCTAssertEqual(activeSlides(), 0, "Live resizing follows the pointer")
    update(false, x: 921)
    XCTAssertEqual(activeSlides(), 1)
    update(true, x: 610)
    XCTAssertEqual(activeSlides(), 2)
    update(false, x: 921, reduced: true)
    XCTAssertEqual(activeSlides(), 0)
  }

  func testTextColumnsFitEverySidebarStateAndStillRespondToResizing() {
    for width: CGFloat in [920, 1150, 1470, 1660] {
      for sidebar: CGFloat in [204, 222, 350] {
        let layout = ColumnLayout(window: width, sidebar: sidebar, preferredList: 246)
        for inset: CGFloat in [0, sidebar] {
          let available = width - inset
          let side = ColumnLayout.inspector(width: available, sidebarHidden: inset == 0)
          XCTAssertLessThanOrEqual(layout.article, available - side - 1)
          XCTAssertLessThanOrEqual(layout.definition, side)
          // The word list yields space when fewer than 350 points remain for detail.
          let list = inset == 0 ? 308 : min(246, available - 350)
          XCTAssertLessThanOrEqual(layout.detail, available - list - 1)
          XCTAssertGreaterThan(layout.article, 0)
        }
      }
    }
    let narrow = ColumnLayout(window: 920, sidebar: 222, preferredList: 246)
    let wide = ColumnLayout(window: 1660, sidebar: 222, preferredList: 246)
    XCTAssertGreaterThan(wide.article, narrow.article)
    XCTAssertGreaterThan(wide.detail, narrow.detail)
    XCTAssertLessThan(
      ColumnLayout(window: 920, sidebar: 222, preferredList: 300).detail, narrow.detail)
  }

  @MainActor func testGutterChangeKeepsPartialLineAndWraps() throws {
    _ = NSApplication.shared
    let scroll = ReadingText.ReadingScroll(frame: NSRect(x: 0, y: 0, width: 380, height: 240))
    let view = ReadingText.PassageView(frame: scroll.bounds)
    view.articleID = UUID()
    view.measure = 380
    view.autoresizingMask = [.width]
    view.isVerticallyResizable = true
    view.textContainer?.widthTracksTextView = true
    view.string = String(
      repeating: "A walk along the coast. The boat was still close to shore. ", count: 100)
    scroll.documentView = view
    let manager = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    scroll.setFrameSize(NSSize(width: 400, height: 240))
    scroll.layoutSubtreeIfNeeded()
    manager.ensureLayout(for: container)
    let width = container.size.width
    scroll.contentView.scroll(to: CGPoint(x: 0, y: 7))
    for size: CGFloat in [640, 410, 575, 400] {
      scroll.setFrameSize(NSSize(width: size, height: 240))
      scroll.layoutSubtreeIfNeeded()
      manager.ensureLayout(for: container)
      XCTAssertEqual(scroll.contentView.bounds.minY, 7, accuracy: 1)
      XCTAssertEqual(container.size.width, width, accuracy: 1)
    }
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
