import SwiftUI
import XCTest

@testable import Folio

final class MotionTests: XCTestCase {
  @MainActor func testStudyCoverFitsTheButtonAndEndsAtTheWindowEdges() {
    for sidebar: CGFloat? in [nil, 204, 222, 350] {
      let rect = CGRect(x: 0, y: 0, width: 1150, height: 740)
      var cover = StudyCover(sidebar: sidebar, progress: 0)
      let start = cover.opening(in: rect)
      if let sidebar {
        XCTAssertEqual(start, CGRect(x: 14, y: 54, width: sidebar - 28, height: 36))
      } else {
        XCTAssertEqual(start.midX, rect.midX)
        XCTAssertEqual(start.midY, rect.midY)
      }
      for step in [0.1, 0.6, 0.3, 0.75, 1.0] {
        cover.progress = step
        XCTAssertTrue(rect.contains(cover.opening(in: rect)))
        XCTAssertTrue(cover.opening(in: rect).contains(start))
      }
      XCTAssertEqual(cover.opening(in: rect), rect)
    }
  }

  func testStudyWordMeetsAtOneSizeEvenWhenTheRevealReverses() {
    for step in Array(0...100) + Array((0...75).reversed()) + Array(0...100) {
      let t = Double(step) / 100
      let front = StudyMotion.scale(answer: false, visibility: 1 - t) * Headword.Size.study.rawValue
      let back = StudyMotion.scale(answer: true, visibility: t) * Headword.Size.standard.rawValue
      XCTAssertEqual(front, back, accuracy: 0.001)
      XCTAssertEqual(front, 66 - 24 * t, accuracy: 0.001)
      let visibility = Motion.progress(t, from: 0.38, to: 0.62)
      XCTAssertEqual(visibility + Motion.progress(1 - t, from: 0.38, to: 0.62), 1, accuracy: 0.001)
    }
  }

  func testSpringTracksIncludeTheTailAndRetargetFromTheVisibleScale() {
    for curve in [Motion.disclosure, StudyMotion.reveal] {
      XCTAssertEqual(curve.samples.first, 0)
      XCTAssertEqual(curve.samples.last, 1)
      XCTAssertGreaterThan(curve.duration, curve.response)
      XCTAssertGreaterThanOrEqual(curve.samples.count - 1, Int(ceil(curve.duration * 120)))
      for (a, b) in zip(curve.samples, curve.samples.dropFirst()) {
        XCTAssertGreaterThan(b, a)
      }
    }
    for hidden in [42.0 / 66, 66.0 / 42, 0.965] {
      for t in StudyMotion.reveal.samples {
        let scale = hidden + t * (1 - hidden)
        XCTAssertEqual(StudyMotion.visibility(scale: scale, hiddenScale: hidden), t, accuracy: 1e-8)
      }
    }
  }

  @MainActor func testChangingWordMovesOnlyTheNewDocumentAndSkipsRepeatedUpdates() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 340, height: 400), styleMask: .borderless,
      backing: .buffered, defer: false, screen: screen)
    let root = PaneMotion<Color>.Root(content: .white, values: EnvironmentValues())
    let host = PaneMotion<Color>.Host(content: root, reveal: false)
    window.contentView = host
    let layer = try XCTUnwrap(host.root.layer)
    for inspector in [false, true] {
      let word = WordEntrance(id: UUID(), word: "tide", inspector: inspector)
      host.show(word, reduced: false)
      let group = try XCTUnwrap(layer.animation(forKey: "bench.word") as? CAAnimationGroup)
      XCTAssertEqual(group.duration, Motion.selection.duration)
      XCTAssertEqual(group.preferredFrameRateRange.preferred, Float(screen.maximumFramesPerSecond))
      let move = try XCTUnwrap(group.animations?.first as? CABasicAnimation)
      XCTAssertEqual(
        move.keyPath, inspector ? "transform.translation.y" : "transform.translation.x")
      XCTAssertNil(host.layer?.animation(forKey: "bench.word"))
      layer.removeAnimation(forKey: "bench.word")
      host.show(word, reduced: false)
      XCTAssertNil(
        layer.animation(forKey: "bench.word"), "A note edit should not restart the entrance")
    }
    let next = WordEntrance(id: UUID(), word: "shore", inspector: true)
    host.show(next, reduced: false)
    host.show(next, reduced: true)
    XCTAssertNil(layer.animation(forKey: "bench.word"))
  }

  @MainActor func testReversingAStudyTurnKeepsOnlyItsTwoCardsAndReleasesOnResize() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let stage = StudyDeck.Stage<NSView>(frame: CGRect(x: 0, y: 0, width: 920, height: 500))
    let first = NSView()
    let second = NSView()
    func display(_ view: NSView, reduced: Bool = false) {
      stage.install(view, on: reduced ? nil : screen) { _, _, _ in true }
    }
    display(first)
    display(second)
    display(first)
    XCTAssertTrue(stage.current === first)
    XCTAssertTrue(stage.previous === second)
    XCTAssertTrue(second.isAccessibilityHidden())
    XCTAssertFalse(first.isAccessibilityHidden())
    XCTAssertEqual(stage.subviews.count, 2)
    stage.setFrameSize(CGSize(width: 1000, height: 600))
    XCTAssertNil(stage.previous)
    XCTAssertNil(second.superview)
    XCTAssertEqual(first.frame, stage.bounds)
    display(second)
    display(second, reduced: true)
    XCTAssertTrue(stage.current === second)
    XCTAssertNil(stage.previous)
    XCTAssertNil(first.superview)
  }

  func testPassageLinesArriveInOrderAndNeverOverlapTheOutgoingTranslation() {
    for step in 0...100 {
      let t = Double(step) / 100
      var previous = 1.0
      for line in 1...8 {
        let opacity = PassageMotion.lowerOpacity(t, line: line)
        XCTAssertLessThanOrEqual(opacity, previous)
        XCTAssertEqual(opacity * PassageMotion.lowerOpacity(1 - t), 0)
        if step == 100 { XCTAssertEqual(opacity, 1) }
        previous = opacity
      }
    }
  }

  @MainActor func testStudyTitleReturnsToItsLiveScrollViewOnResizeAndReducedMotion() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(folder: folder)
    let entry = Entry(book: "Coast", data: ["word": "at the water's edge", "meaning": "岸边"])
    try store.commit(Library(entries: [entry]))
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      throw XCTSkip("Requires animated transitions")
    }
    func deck(_ reveal: Bool) -> some View {
      StudyDeck(entry: entry, position: 0, revealed: reveal)
        .environmentObject(store).environmentObject(store.settings)
        .environmentObject(store.voicePlayer)
    }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 920, height: 480), styleMask: .borderless,
      backing: .buffered, defer: false, screen: screen)
    let view = NSHostingView(rootView: deck(false))
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    func stage(_ root: NSView) -> StudyDeck.Stage<StudyDeck.Card>? {
      if let stage = root as? StudyDeck.Stage<StudyDeck.Card> { return stage }
      return root.subviews.lazy.compactMap(stage).first
    }
    let card = try XCTUnwrap(stage(view)?.current)
    let front = try XCTUnwrap(card.current?.title.slot)
    XCTAssertTrue(front.label.superview === front)
    view.rootView = deck(true)
    view.layoutSubtreeIfNeeded()
    let back = try XCTUnwrap(card.current?.title.slot)
    XCTAssertTrue(back.label.superview === card.current)
    XCTAssertNotNil(back.label.layer?.animation(forKey: StudyMotion.key))
    window.setContentSize(CGSize(width: 1060, height: 540))
    view.layoutSubtreeIfNeeded()
    XCTAssertTrue(back.label.superview === back)
    XCTAssertNil(card.previous)
    view.rootView = deck(false)
    view.layoutSubtreeIfNeeded()
    card.install(try XCTUnwrap(card.current), on: nil) { _, _, _ in
      XCTFail("Reduced motion must settle without a new reveal")
      return false
    }
    view.layoutSubtreeIfNeeded()
    let restored = try XCTUnwrap(card.current?.title.slot)
    XCTAssertTrue(restored.label.superview === restored)
    XCTAssertNil(restored.label.layer?.animation(forKey: StudyMotion.key))
    XCTAssertNil(card.previous)
  }

  @MainActor func testLensReleasesFromItsDraggedWidthAndCancelsOnResize() throws {
    _ = NSApplication.shared
    guard NSScreen.main != nil else { throw XCTSkip("Requires a display") }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 114, height: 34),
      styleMask: .borderless, backing: .buffered, defer: false)
    let surface = LiquidHighlight.Surface()
    window.contentView = surface
    surface.lens.bounds.size = CGSize(width: 54, height: 28)
    func widths() throws -> [CGFloat] {
      let animation = try XCTUnwrap(
        surface.lens.animation(forKey: "bench.lens.width") as? CAKeyframeAnimation)
      return try XCTUnwrap(animation.values as? [CGFloat])
    }
    surface.reshape(from: 54, travel: 54, motion: .selection, animated: true)
    let stops = try widths()
    XCTAssertEqual(stops.count, 3)
    XCTAssertGreaterThan(stops[1], stops[0])
    XCTAssertEqual(stops.last, 54)
    surface.wasDragging = true
    surface.reshape(from: 62, travel: 19, motion: .selection, animated: true)
    XCTAssertEqual(try widths(), [62, 54])
    XCTAssertEqual(surface.lens.animationKeys()?.count, 1)
    surface.reshape(from: 54, travel: 0, motion: .selection, animated: false)
    XCTAssertTrue((surface.lens.animationKeys() ?? []).isEmpty)
  }

  @MainActor func testMovingEdgeLosesItsShadowAtRestAndWhenMotionIsReduced() throws {
    _ = NSApplication.shared
    guard let screen = NSScreen.main else { throw XCTSkip("Requires a display") }
    let layer = CALayer()
    for motion in [Motion.sidebar, .pane, .pane] {
      motion.liftEdge(layer, on: screen, animated: true)
      let edge = try XCTUnwrap(layer.animation(forKey: "bench.edge") as? CAKeyframeAnimation)
      XCTAssertEqual(edge.duration, motion.duration)
      XCTAssertEqual(edge.keyPath, "shadowOpacity")
      XCTAssertEqual(layer.shadowOpacity, 0)
      XCTAssertEqual(layer.animationKeys()?.count, 1)
    }
    Motion.pane.liftEdge(layer, on: screen, animated: false)
    XCTAssertTrue((layer.animationKeys() ?? []).isEmpty)
  }

  func testReducedMotionBypassesEveryCustomTiming() {
    for motion in Motion.allCases {
      XCTAssertNil(motion.animation(reduced: true))
      XCTAssertNotNil(motion.animation(reduced: false))
    }
    for response in Motion.Response.allCases {
      XCTAssertNil(response.animation(reduced: true))
      XCTAssertNotNil(response.animation(reduced: false))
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
    motion.slide(layer, from: 0, to: distance, on: screen, animated: true)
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

  @MainActor func testStudyCoverKeepsThenReleasesLibraryContentAndAcceptsReversal() throws {
    _ = NSApplication.shared
    guard NSScreen.main != nil else { throw XCTSkip("Requires a display") }
    func panel(_ color: Color, _ phase: LibraryPhase) -> some View {
      PaneMotion(reading: false, destination: 0) { color }.environment(\.libraryPhase, phase)
    }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 320, height: 240),
      styleMask: .borderless, backing: .buffered, defer: false)
    let view = NSHostingView(rootView: panel(.red, .visible))
    window.contentView = view
    func host(_ root: NSView) -> PaneMotion<Color>.Host? {
      if let pane = root as? PaneMotion<Color>.Host { return pane }
      return root.subviews.lazy.compactMap(host).first
    }
    view.layoutSubtreeIfNeeded()
    let original = try XCTUnwrap(host(view))
    func change(_ color: Color, _ phase: LibraryPhase, expected: Color) {
      view.rootView = panel(color, phase)
      view.layoutSubtreeIfNeeded()
      XCTAssertTrue(host(view) === original)
      XCTAssertEqual(original.root.rootView.content, expected)
    }
    change(.clear, .covering, expected: .red)
    change(.blue, .visible, expected: .blue)
    change(.clear, .covering, expected: .blue)
    change(.clear, .covered, expected: .clear)
    change(.red, .covered, expected: .clear)
    change(.green, .visible, expected: .green)
  }

  func testSearchAndRowEdgesFollowSidebarThroughReversals() {
    let columns = SidebarColumns(window: 1150, sidebar: 222)
    for step in [0, 1, 4, 7, 3, 0, 5, 9, 10] {
      let progress = CGFloat(step) / 10
      let width = columns.listWidth(preferred: 320, drag: 0, progress: progress)
      let divider = 222 * progress + width
      XCTAssertEqual(divider, 390 + 152 * progress, accuracy: 0.001)
    }
    XCTAssertEqual(columns.listWidth(preferred: 246, drag: 10, progress: 0), 400)
    let narrow = SidebarColumns(window: 920, sidebar: 350)
    XCTAssertEqual(narrow.shown.lowerBound, 274)
    XCTAssertEqual(narrow.shown.upperBound, 274)
  }

  func testTextColumnsFitEverySidebarStateAndStillRespondToResizing() {
    for window: CGFloat in [920, 1150, 1470, 1660] {
      for sidebar: CGFloat in [204, 222, 350] {
        let columns = SidebarColumns(window: window, sidebar: sidebar)
        for hidden in [false, true] {
          let available = hidden ? window : window - sidebar
          let range = hidden ? columns.hidden : columns.shown
          XCTAssertEqual(range.lowerBound, ReadingTabs.minimumReaderWidth(sidebarHidden: hidden))
          XCTAssertEqual(available - range.upperBound - 1, SidebarColumns.minimumDetail)
          for preference: CGFloat in [212, 246, 400, 720, 1400] {
            let middle = columns.listWidth(preferred: preference, drag: 0, progress: hidden ? 0 : 1)
            let right = available - middle - 1
            let layout = ColumnLayout(middle: middle, right: right)
            XCTAssertLessThanOrEqual(layout.article, middle)
            XCTAssertLessThanOrEqual(layout.definition, right)
            XCTAssertLessThanOrEqual(layout.detail, right)
            XCTAssertGreaterThanOrEqual(right, SidebarColumns.minimumDetail)
          }
        }
      }
    }
    let original = ColumnLayout(middle: 400, right: 527)
    XCTAssertEqual(original, ColumnLayout(middle: 400, right: 749, shownRight: 527))
    let wider = ColumnLayout(middle: 620, right: 307)
    XCTAssertGreaterThan(wider.article, original.article)
    XCTAssertLessThan(wider.definition, original.definition)
    XCTAssertLessThan(wider.detail, original.detail)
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
