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
      rootView: VocabularyList().environmentObject(store).environmentObject(store.settings))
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
