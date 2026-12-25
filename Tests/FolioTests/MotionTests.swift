import SwiftUI
import XCTest

@testable import Folio

final class MotionTests: XCTestCase {
  func testReducedMotionBypassesEveryCustomTiming() {
    for motion in [Motion.feedback, .selection, .sidebar, .pane] {
      XCTAssertNil(motion.animation(reduced: true))
      XCTAssertNotNil(motion.animation(reduced: false))
    }
    XCTAssertLessThan(Motion.feedback.duration, Motion.selection.duration)
    XCTAssertLessThan(Motion.selection.duration, Motion.pane.duration)
  }

  @MainActor func testSelectionLimitsDisplacementAcrossTwoRefreshes() throws {
    try checkSteps(.selection, distance: (ReadingTabs.width - 6) / 2, maximum: 16)
  }

  @MainActor func testSidebarLimitsDisplacementAcrossTwoRefreshes() throws {
    // Include the widest draggable sidebar. The reader, search field and
    // mask all use this same curve, even after an interrupted transition.
    for distance in [222.0, 350.0] {
      try checkSteps(.sidebar, distance: distance, maximum: distance * 0.24)
    }
  }

  @MainActor func testInspectorLimitsNewDisplacementOnReversal() throws {
    try checkSteps(.pane, distance: 465, maximum: 465 * 0.24 + 4, firstFrame: 4.5)
  }

  @MainActor private func checkSteps(
    _ motion: Motion, distance: CGFloat, maximum: CGFloat, firstFrame: CGFloat? = nil
  ) throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let layer = CALayer()
    motion.slide(
      layer, from: 0, to: distance, on: screen, animated: true, stretch: motion == .selection)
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
    if let firstFrame { XCTAssertLessThan(position(at: gap / 2), firstFrame) }
    XCTAssertLessThan(steps.max()!, maximum)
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
        reading: true, inspecting: inspecting,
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

  @MainActor func testSidebarMovesPaneAndMaskTogetherWithoutAnimatingResize() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 920, height: 642),
      styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
    let root = PaneMotion<Color>.Root(content: .white, values: EnvironmentValues())
    let host = PaneMotion<Color>.Host(content: root, reveal: true)
    window.contentView = host
    func update(hidden: Bool, width: CGFloat = 222, reduced: Bool = false) {
      host.update(
        reading: false, inspecting: false, destination: hidden ? 0 : width,
        revealFrom: hidden ? 308 : 246, reduceMotion: reduced, sidebarHidden: hidden)
    }
    let layer = try XCTUnwrap(host.layer)
    let mask = try XCTUnwrap(layer.mask)
    func slides(_ layer: CALayer) -> [CAAnimationGroup] {
      (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CAAnimationGroup }
    }
    update(hidden: false)
    update(hidden: false, width: 230)
    XCTAssertTrue(slides(layer).isEmpty)
    update(hidden: true)
    for (target, delta) in [(layer, 230.0), (mask, -62.0)] {
      let group = try XCTUnwrap(slides(target).first)
      XCTAssertEqual(group.duration, Motion.sidebar.duration)
      XCTAssertEqual(group.preferredFrameRateRange.preferred, Float(screen.maximumFramesPerSecond))
      let movement = try XCTUnwrap(group.animations?.first as? CABasicAnimation)
      XCTAssertEqual(movement.fromValue as? Double, delta)
    }
    update(hidden: false)
    XCTAssertEqual(slides(layer).count, 2)
    XCTAssertEqual(slides(mask).count, 2)
    update(hidden: true, reduced: true)
    XCTAssertTrue(slides(layer).isEmpty)
    XCTAssertTrue(slides(mask).isEmpty)
    XCTAssertEqual(mask.position.x, 308)
  }

  @MainActor func testSidebarFadeKeepsLabelsStationaryAndReverses() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let layer = CALayer()
    // Simulate a partially faded button. A reversal replaces the fade,
    // never stacking an opacity delta on top of a clamped model value.
    Motion.sidebar.fade(layer, from: 0.35, to: 0, on: screen, animated: true)
    XCTAssertEqual(layer.opacity, 0)
    Motion.sidebar.fade(layer, from: 0, to: 1, on: screen, animated: true)
    XCTAssertEqual(layer.opacity, 1)
    let keys = try XCTUnwrap(layer.animationKeys())
    XCTAssertEqual(keys.count, 1)
    let fade = try XCTUnwrap(layer.animation(forKey: keys[0]) as? CABasicAnimation)
    XCTAssertEqual(fade.duration, Motion.sidebar.duration)
    XCTAssertEqual(fade.keyPath, "opacity")
    XCTAssertFalse(fade.isAdditive)
    XCTAssertEqual(fade.fromValue as? Float, 0.35)
    XCTAssertEqual(fade.toValue as? Float, 1)
    Motion.sidebar.fade(layer, from: 1, to: 0, on: screen, animated: false)
    XCTAssertEqual(layer.opacity, 0)
    XCTAssertTrue((layer.animationKeys() ?? []).isEmpty)
  }

  @MainActor func testThemeUpdatesWithoutMovingPane() throws {
    _ = NSApplication.shared
    guard NSScreen.main != nil else { throw XCTSkip("Requires a display") }
    let image = NSImage(size: NSSize(width: 20, height: 10))
    let panel = PaneMotion(reading: false, destination: 222) { Color.clear }
    func content(_ theme: BenchTheme, fit: Bool) -> some View {
      panel.environment(\.benchTheme, theme).environment(\.fitBackground, fit)
        .environment(\.customBackdrop, fit ? image : nil)
        .environment(\.backgroundStrength, fit ? 0.8 : 0.4)
    }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
      styleMask: .borderless, backing: .buffered, defer: false)
    let view = NSHostingView(rootView: content(.rosefall, fit: false))
    window.contentView = view
    func host(_ root: NSView) -> PaneMotion<Color>.Host? {
      if let item = root as? PaneMotion<Color>.Host { return item }
      for subview in root.subviews {
        if let item = host(subview) { return item }
      }
      return nil
    }
    view.layoutSubtreeIfNeeded()
    let pane = try XCTUnwrap(host(view))
    XCTAssertEqual(pane.root.rootView.values.benchTheme, .rosefall)
    view.rootView = content(.crayon, fit: true)
    view.layoutSubtreeIfNeeded()
    XCTAssertTrue(host(view) === pane)
    let values = pane.root.rootView.values
    XCTAssertEqual(values.benchTheme, .crayon)
    XCTAssertTrue(values.fitBackground)
    XCTAssertTrue(values.customBackdrop === image)
    XCTAssertFalse((pane.layer?.animationKeys() ?? []).contains { $0.hasPrefix("bench.slide.") })
    XCTAssertEqual(values.backgroundStrength, 0.8)
  }

  func testSearchAndRowEdgesFollowSidebarThroughReversals() {
    let columns = SidebarColumns(window: 1150, sidebar: 222)
    for step in [0, 1, 4, 7, 3, 0, 5, 9, 10] {
      let progress = CGFloat(step) / 10
      let width = columns.listWidth(preferred: 246, drag: 0, progress: progress)
      let divider = 222 * progress + width
      XCTAssertEqual(divider, 308 + 160 * progress, accuracy: 0.001)
    }
    // Drag from the visible edge even if the saved preference is out of range.
    XCTAssertEqual(columns.listWidth(preferred: 246, drag: 10, progress: 0), 318)
    let narrow = SidebarColumns(window: 920, sidebar: 350)
    XCTAssertEqual(narrow.listWidth(preferred: 380, drag: -8, progress: 1), 212)
    XCTAssertEqual(narrow.listWidth(preferred: 380, drag: 0, progress: 0.5), 300)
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
    let updates = UpdateController()
    updates.offer(version: "2.0") { _ in XCTFail("Showing a badge must not install") }
    for hidden in [false, true] {
      let bar = ControlBar(avoidsWindowButtons: hidden) {
        if hidden { SidebarToggle(hidden: .constant(true)) }
        ReadingTabs(reading: false) {}
        Spacer(minLength: 0)
        IconAction(symbol: "magnifyingglass", title: "Search") {}
      }
      let size = NSHostingView(rootView: bar.environmentObject(updates)).fittingSize
      XCTAssertLessThanOrEqual(size.width, ReadingTabs.minimumListWidth(sidebarHidden: hidden) + 1)
      XCTAssertEqual(size.height, ControlMetrics.barHeight, accuracy: 1)
    }
  }
}
