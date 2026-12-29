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

  @MainActor func testSinglePassageKeepsItsSizeWithoutAStandbyCopy() {
    for progress: CGFloat in [0, 0.5, 1] {
      let size = measure(PassageLayout(progress: progress) {
        Color.clear.frame(width: 331, height: 72)
      })
      XCTAssertEqual(size, CGSize(width: 331, height: 72))
    }
  }

  @MainActor func testPassageInterpolatesMeasuredLineLayoutsInBothDirections() {
    let sentence = "At low **tide** we walked out to the lighthouse."
    func size(_ progress: CGFloat) -> CGSize {
      measure(
        PassageLayout(progress: progress) {
          ExampleSentence(text: sentence).font(.system(size: 23, design: .serif))
            .fixedSize(horizontal: false, vertical: true).frame(width: 600)
          ExampleSentence(text: sentence).font(.system(size: 23, design: .serif))
            .fixedSize(horizontal: false, vertical: true).frame(width: 270)
        })
    }
    let words = size(0)
    let reading = size(1)
    XCTAssertGreaterThan(reading.height, words.height)
    for progress: CGFloat in [0.25, 0.5, 0.75, 0.5, 0.25] {
      let frame = size(progress)
      XCTAssertEqual(frame.width, 600 - 330 * progress, accuracy: 1)
      XCTAssertEqual(
        frame.height, words.height + (reading.height - words.height) * progress, accuracy: 1)
    }
  }

  func testDividerReflowAndModeSwitchShareTheOutgoingLayout() {
    let start = PassageFrame(reading: false, width: 605)
    let wrapped = PassageFrame(reading: false, width: 493)
    let lookup = PassageFrame(reading: true, width: 319)
    var frames = PassageFrames(first: start, second: start)
    let live = PassageFrame(reading: false, width: 598)
    frames.move(to: live, rewrapped: false)
    XCTAssertEqual(frames.visible, live)
    XCTAssertFalse(frames.showingSecond)
    for next in [wrapped, start, wrapped, lookup, wrapped, lookup, start] {
      let old = frames.visible
      let previousLayer = frames.showingSecond
      frames.move(to: next)
      XCTAssertEqual(frames.visible, next)
      XCTAssertEqual(previousLayer ? frames.second : frames.first, old)
      frames.move(to: next)
      XCTAssertNotEqual(frames.showingSecond, previousLayer, "Do not restart an unchanged layout")
    }
  }

  func testPassageTranslationAndWrappedLinesDoNotOverprintEachOther() {
    XCTAssertEqual(PassageMotion.lowerOpacity(0), 0)
    XCTAssertEqual(PassageMotion.lowerOpacity(1), 1)
    for step in 0...100 {
      let progress = Double(step) / 100
      let page = PassageMotion.lowerOpacity(progress)
      let lookup = PassageMotion.lowerOpacity(1 - progress)
      XCTAssertEqual(page * lookup, 0)
    }
  }

  @MainActor func testHeadwordWrapsInNarrowInspector() {
    let phrase = "a long phrase that would not fit into the inspector on one line"
    let narrow = measure(Headword(phrase, size: .compact).frame(width: 200))
    let wide = measure(Headword(phrase, size: .compact).frame(width: 540))
    XCTAssertGreaterThan(narrow.height, wide.height)
  }

  @MainActor func testWordRowSuppressesNativeHighlightBeforeMouseDownAndRestoresOnDetach() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 246, height: 60), styleMask: .borderless,
      backing: .buffered, defer: false)
    let row = NSTableRowView(frame: window.contentView!.bounds)
    row.selectionHighlightStyle = .regular
    window.contentView = row
    func content(selected: Bool) -> some View {
      WordListRow(word: "ripple", selected: selected) {
        EmptyView()
      } subtitle: {
        Text("涟漪")
      }
    }
    let host = NSHostingView(rootView: content(selected: false))
    host.frame = row.bounds
    row.addSubview(host)
    row.layoutSubtreeIfNeeded()
    XCTAssertEqual(row.selectionHighlightStyle, .none)
    // The native row changes before SwiftUI updates the selected word.
    row.isSelected = true
    XCTAssertEqual(row.selectionHighlightStyle, .none)
    host.rootView = content(selected: true)
    row.layoutSubtreeIfNeeded()
    XCTAssertEqual(row.selectionHighlightStyle, .none)
    row.isSelected = false
    host.rootView = content(selected: false)
    row.layoutSubtreeIfNeeded()
    XCTAssertEqual(row.selectionHighlightStyle, .none)
    host.removeFromSuperview()
    XCTAssertEqual(row.selectionHighlightStyle, .regular)
  }

  @MainActor func testVocabularyRemeasurementPreservesTopBounce() throws {
    _ = NSApplication.shared
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(folder: folder)
    let entries = (0..<12).map {
      Entry(book: "Coast", data: ["word": "tide \($0)", "meaning": "潮汐"])
    }
    try store.commit(Library(entries: entries))
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 246, height: 570), styleMask: .borderless,
      backing: .buffered, defer: false)
    let view = NSHostingView(
      rootView: VocabularyList(entries: store.visible)
        .environmentObject(store).environmentObject(store.settings))
    window.contentView = view
    view.layoutSubtreeIfNeeded()

    func findTable(in view: NSView) -> NSTableView? {
      if let table = view as? NSTableView { return table }
      for child in view.subviews {
        if let table = findTable(in: child) { return table }
      }
      return nil
    }
    let table = try XCTUnwrap(findTable(in: view))
    let clip = try XCTUnwrap(table.enclosingScrollView?.contentView)
    XCTAssertEqual(table.numberOfRows, entries.count)
    XCTAssertEqual(table.rowHeight + table.intercellSpacing.height, table.rect(ofRow: 0).height)
    let height = table.frame.height
    clip.scroll(to: CGPoint(x: 0, y: -188))
    table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
    view.layoutSubtreeIfNeeded()
    XCTAssertEqual(table.frame.height, height)
    XCTAssertEqual(clip.bounds.minY, -188)
  }

  @MainActor func testRapidResizeRoundTripKeepsReadingPosition() throws {
    _ = NSApplication.shared
    let scroll = ReadingText.ReadingScroll(frame: NSRect(x: 0, y: 0, width: 630, height: 340))
    let view = ReadingText.PassageView(frame: scroll.bounds)
    view.articleID = UUID()
    view.measure = 630
    view.autoresizingMask = [.width]
    view.isVerticallyResizable = true
    view.textContainer?.widthTracksTextView = true
    view.string = String(
      repeating: "At low tide we walked out to the lighthouse along the sandy shore. ", count: 150)
    scroll.documentView = view
    scroll.layoutSubtreeIfNeeded()
    let manager = try XCTUnwrap(view.layoutManager)
    let container = try XCTUnwrap(view.textContainer)
    manager.ensureLayout(for: container)
    for top: CGFloat in [411, 731] {
      scroll.contentView.scroll(to: CGPoint(x: 0, y: top))
      for width: CGFloat in [340, 630, 460, 410, 370, 510, 630, 340, 630] {
        view.measure = width
        scroll.setFrameSize(NSSize(width: width, height: width / 2 + 25))
        scroll.layoutSubtreeIfNeeded()
      }
      XCTAssertEqual(scroll.contentView.bounds.minY, top, accuracy: 1)
    }
  }

  @MainActor func testSheetActionsFitCompactEditorWithLongTitle() {
    let buttons = SheetActions(confirmTitle: "Restore and replace", cancel: {}, confirm: {})
    let size = measure(buttons)
    XCTAssertGreaterThanOrEqual(size.height, ControlMetrics.compactHeight)
    XCTAssertLessThanOrEqual(size.width, 360)
  }
}
