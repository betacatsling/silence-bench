import SwiftUI
import XCTest

@testable import Folio

final class ReadingPositionTests: XCTestCase {
  @MainActor private func readingScroll(in view: NSView) -> ReadingText.ReadingScroll? {
    if let scroll = view as? ReadingText.ReadingScroll { return scroll }
    for child in view.subviews {
      if let scroll = readingScroll(in: child) { return scroll }
    }
    return nil
  }

  @MainActor func testLookupMovesSelectionWithoutAddingAnUnderline() throws {
    _ = NSApplication.shared
    let saved = ReadingMark(range: NSRange(location: 0, length: 4), entryID: UUID(), word: "wave")
    let lookup = ReadingMark(range: NSRange(location: 5, length: 4), word: "wave")
    let article = ReadingArticle(
      book: "Book", title: "Sea", source: "", path: "", text: "wave wave", styles: [],
      marks: [saved])
    func reader(_ active: ReadingMark?, size: Double = 18) -> some View {
      ReadingText(article: article, active: active, jump: nil, size: size, choose: { _ in })
        .frame(width: 440, height: 250)
    }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 440, height: 250),
      styleMask: .borderless, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: reader(saved))
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let view = try XCTUnwrap(readingScroll(in: host)?.documentView as? ReadingText.PassageView)
    let manager = try XCTUnwrap(view.layoutManager)
    func background(_ mark: ReadingMark) -> NSColor? {
      manager.temporaryAttribute(
        .backgroundColor, atCharacterIndex: mark.range.location, effectiveRange: nil) as? NSColor
    }
    let color = try XCTUnwrap(background(saved))
    for size: Double in [18, 24] {
      host.rootView = reader(lookup, size: size)
      host.layoutSubtreeIfNeeded()
      XCTAssertNil(background(saved))
      XCTAssertEqual(background(lookup), color)
      XCTAssertNotNil(
        manager.temporaryAttribute(.underlineStyle, atCharacterIndex: 0, effectiveRange: nil))
      XCTAssertNil(
        manager.temporaryAttribute(.underlineStyle, atCharacterIndex: 5, effectiveRange: nil))
    }
    host.rootView = reader(nil, size: 24)
    host.layoutSubtreeIfNeeded()
    XCTAssertNil(background(lookup))
  }

  @MainActor func testDragHighlightsWordsAcrossParagraphsAndKeepsNativeCopyRange() throws {
    _ = NSApplication.shared
    let saved = ReadingMark(range: NSRange(location: 0, length: 4), entryID: UUID(), word: "tide")
    let article = ReadingArticle(
      book: "Book", title: "Sea", source: "", path: "", text: "tide and\n\nshore",
      styles: [], marks: [saved])
    var chosen: NSRange?
    func reader(_ active: ReadingMark?) -> some View {
      ReadingText(article: article, active: active, jump: nil, size: 18) { chosen = $0 }
        .frame(width: 440, height: 250)
    }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 440, height: 250),
      styleMask: .borderless, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: reader(saved))
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let view = try XCTUnwrap(readingScroll(in: host)?.documentView as? ReadingText.PassageView)
    let manager = try XCTUnwrap(view.layoutManager)
    func color(_ index: Int) -> NSColor? {
      manager.temporaryAttribute(.backgroundColor, atCharacterIndex: index, effectiveRange: nil)
        as? NSColor
    }
    let tint = try XCTUnwrap(color(0))
    XCTAssertEqual(view.selectedTextAttributes[.backgroundColor] as? NSColor, .clear)
    let drag = NSRange(location: 6, length: 7)
    view.setSelectedRanges([NSValue(range: drag)], affinity: .downstream, stillSelecting: true)
    XCTAssertNil(color(0))
    XCTAssertNil(color(5))
    XCTAssertEqual(color(6), tint)
    XCTAssertNil(color(8))
    XCTAssertNil(color(9))
    XCTAssertEqual(color(12), tint)
    XCTAssertNil(color(13))
    XCTAssertNil(chosen)

    view.setSelectedRange(drag)
    let event = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)
    )
    view.mouseUp(with: event)
    let phrase = try XCTUnwrap(chosen)
    XCTAssertEqual(article.string(phrase), "and\n\nshore")
    host.rootView = reader(ReadingMark(range: phrase, word: article.string(phrase)))
    host.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.selectedRange(), drag)
    XCTAssertEqual(color(5), tint)
    XCTAssertNil(color(8))
    XCTAssertEqual(color(14), tint)

    host.rootView = reader(saved)
    host.layoutSubtreeIfNeeded()
    XCTAssertEqual(view.selectedRange().length, 0)
    XCTAssertEqual(color(0), tint)
    XCTAssertNil(color(6))
    XCTAssertNil(color(12))
  }

  @MainActor func testReflowRoundTripsKeepTheSameLineUntilTheUserScrolls() throws {
    _ = NSApplication.shared
    let scroll = ReadingText.ReadingScroll(frame: NSRect(x: 0, y: 0, width: 360, height: 240))
    let view = ReadingText.PassageView(frame: scroll.bounds)
    view.articleID = UUID()
    view.measure = 360
    view.autoresizingMask = [.width]
    view.isVerticallyResizable = true
    view.textContainer?.widthTracksTextView = true
    view.string = String(
      repeating: "🍃 The waves carry the little boat back to the sandy shore. ", count: 200)
    scroll.documentView = view
    let manager = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    func resize(_ width: CGFloat, measure: CGFloat) {
      view.measure = measure
      scroll.setFrameSize(NSSize(width: width, height: 240))
      scroll.layoutSubtreeIfNeeded()
      manager.ensureLayout(for: container)
    }
    resize(360, measure: 360)
    for y: CGFloat in [950, 720] {
      scroll.contentView.scroll(to: CGPoint(x: 0, y: y))
      let top = scroll.contentView.bounds.minY
      let glyph = manager.glyphIndex(
        for: CGPoint(x: 0, y: top - view.textContainerOrigin.y + 1), in: container)
      let character = manager.characterIndexForGlyph(at: glyph)
      func offset() -> CGFloat {
        manager.lineFragmentRect(
          forGlyphAt: manager.glyphIndexForCharacter(at: character), effectiveRange: nil
        ).minY + view.textContainerOrigin.y - scroll.contentView.bounds.minY
      }
      let original = offset()
      for (width, measure): (CGFloat, CGFloat) in [
        (580, 580), (690, 580), (580, 580), (360, 360), (440, 360), (440, 415),
        (440, 360), (360, 360), (632, 581), (402, 370), (360, 360),
      ] {
        resize(width, measure: measure)
        XCTAssertEqual(offset(), original, accuracy: 1, "frame \(width), column \(measure)")
      }
      XCTAssertEqual(scroll.contentView.bounds.minY, top, accuracy: 1)
    }
  }

  @MainActor func testFontChangeKeepsTheSameSentenceInView() throws {
    _ = NSApplication.shared
    let article = ReadingArticle(
      book: "Book", title: "Sea", source: "", path: "",
      text: String(repeating: "The waves carry the boat back to the sandy shore.\n", count: 120),
      styles: [])
    func reader(_ size: Double) -> some View {
      ReadingText(article: article, active: nil, jump: nil, size: size, choose: { _ in })
        .frame(width: 440, height: 250)
    }
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 440, height: 250),
      styleMask: .borderless, backing: .buffered, defer: false)
    let host = NSHostingView(rootView: reader(18))
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let scroll = try XCTUnwrap(readingScroll(in: host))
    let view = try XCTUnwrap(scroll.documentView as? ReadingText.PassageView)
    let manager = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    manager.ensureLayout(for: container)
    scroll.contentView.scroll(to: CGPoint(x: 0, y: 1200))
    let top = scroll.contentView.bounds.minY
    let glyph = manager.glyphIndex(
      for: CGPoint(x: 0, y: top - view.textContainerOrigin.y + 1), in: container)
    let character = manager.characterIndexForGlyph(at: glyph)
    func offset() -> CGFloat {
      manager.lineFragmentRect(
        forGlyphAt: manager.glyphIndexForCharacter(at: character), effectiveRange: nil
      ).minY + view.textContainerOrigin.y - scroll.contentView.bounds.minY
    }
    let original = offset()
    for size: Double in [21, 27, 16, 18] {
      host.rootView = reader(size)
      host.layoutSubtreeIfNeeded()
      XCTAssertEqual(view.fontSize, size)
      XCTAssertEqual(offset(), original, accuracy: 1)
    }
  }

  @MainActor func testResizeDuringASlideKeepsItsRemainingDisplacement() throws {
    _ = NSApplication.shared
    guard NSScreen.main != nil else { throw XCTSkip("Requires a display") }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 920, height: 642),
      styleMask: .borderless, backing: .buffered, defer: false)
    let root = PaneMotion<Color>.Root(content: .white, values: EnvironmentValues())
    let host = PaneMotion<Color>.Host(content: root, reveal: true)
    window.contentView = host
    func update(_ hidden: Bool, _ clip: CGFloat, reduced: Bool = false) {
      host.update(
        reading: false, inspecting: false, destination: hidden ? 0 : 222,
        revealFrom: clip, reduceMotion: reduced, sidebarHidden: hidden)
    }
    let layer = try XCTUnwrap(host.layer)
    let mask = try XCTUnwrap(layer.mask)
    update(false, 246)
    update(true, 308)
    let slides = try XCTUnwrap(layer.animationKeys())
    let clips = try XCTUnwrap(mask.animationKeys())
    update(true, 309)
    XCTAssertEqual(mask.position.x, 309)
    XCTAssertEqual(layer.animationKeys(), slides)
    XCTAssertEqual(mask.animationKeys(), clips)
    update(true, 309, reduced: true)
    XCTAssertTrue((layer.animationKeys() ?? []).isEmpty)
    XCTAssertTrue((mask.animationKeys() ?? []).isEmpty)
  }
}

extension ReadingPositionTests {
  func testDividerDragUsesTheDisplayedEdgeAndIndependentHiddenWidth() {
    let narrow = SidebarColumns(window: 920, sidebar: 350)
    XCTAssertEqual(narrow.shown.resized(380, by: -8), 212)
    XCTAssertEqual(narrow.shown.resized(380, by: 10), 220)
    let normal = SidebarColumns(window: 1150, sidebar: 222)
    for progress in [0.0, 0.25, 0.8, 1.0] {
      let width = normal.listWidth(preferred: 246, whenHidden: 342, drag: 0, progress: progress)
      XCTAssertEqual(width, 342 + (246 - 342) * progress, accuracy: 0.01)
    }
    XCTAssertEqual(normal.listWidth(preferred: 246, whenHidden: 342, drag: -5, progress: 0), 337)
    XCTAssertEqual(normal.listWidth(preferred: 246, whenHidden: 342, drag: -5, progress: 1), 241)
  }
}

extension ReadingPositionTests {
  @MainActor func testWordTextUsesThePaneClockOnFirstVisitAndReversal() throws {
    _ = NSApplication.shared
    guard NSScreen.main != nil else { throw XCTSkip("Requires a display") }
    let layout = ColumnLayout(window: 1150, sidebar: 222, preferredList: 246)
    let opening = layout.wordPosition(
      detailWidth: 681, inspectorWidth: layout.definition, reading: true, wasReading: false)
    let closing = layout.wordPosition(
      detailWidth: 681, inspectorWidth: layout.definition, reading: false, wasReading: true)
    XCTAssertEqual(opening.initial, closing.destination)
    XCTAssertEqual(opening.destination, closing.initial)
    let root = PaneMotion<Color>.Root(content: .white, values: EnvironmentValues())
    let host = PaneMotion<Color>.Host(content: root, reveal: false)
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 1150, height: 740),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    func apply(_ reading: Bool, _ position: WordTextPosition) {
      host.update(
        reading: reading, inspecting: false, destination: position.destination,
        revealFrom: nil, reduceMotion: false, initial: position.initial)
    }
    apply(true, opening)
    apply(false, closing)
    let layer = try XCTUnwrap(host.layer)
    let animations = (layer.animationKeys() ?? []).compactMap {
      layer.animation(forKey: $0) as? CAAnimationGroup
    }
    XCTAssertEqual(animations.count, 2)
    XCTAssertTrue(animations.allSatisfy { $0.duration == Motion.pane.duration })
    let distances = animations.compactMap {
      ($0.animations?.first as? CABasicAnimation)?.fromValue as? CGFloat
    }
    XCTAssertEqual(distances.sorted(), [-12, 12])
  }
}
