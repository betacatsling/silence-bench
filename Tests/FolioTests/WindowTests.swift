import Foundation
import XCTest

@testable import Folio

final class WindowTests: XCTestCase {
  func testRestoredBookIsQuietAndChapterIsVisible() {
    let book = Scope.book("A")
    let chapter = Scope.group("A", "One")
    var sidebar = SidebarDisclosure()
    sidebar.update(from: book, to: book)
    XCTAssertNil(sidebar.expandedBook)
    XCTAssertEqual(sidebar.selection(for: book), book)
    XCTAssertNil(sidebar.toggle("A", in: book))
    XCTAssertEqual(sidebar.expandedBook, "A")

    var restored = SidebarDisclosure()
    restored.update(from: chapter, to: chapter)
    XCTAssertEqual(restored.expandedBook, "A")
    XCTAssertEqual(restored.selection(for: chapter), chapter)
  }

  func testFoldingPreservesChapterAndOnlySwitchingBooksNavigates() {
    var sidebar = SidebarDisclosure()
    let chapter = Scope.group("A", "One")
    sidebar.update(from: .all, to: chapter)
    XCTAssertNil(sidebar.toggle("A", in: chapter))
    XCTAssertNil(sidebar.expandedBook)
    XCTAssertEqual(sidebar.selection(for: chapter), .book("A"))

    XCTAssertNil(sidebar.toggle("A", in: chapter))
    XCTAssertEqual(sidebar.selection(for: chapter), chapter)
    let target = sidebar.toggle("B", in: chapter)
    XCTAssertEqual(target, .book("B"))
    sidebar.update(from: chapter, to: target)
    XCTAssertEqual(sidebar.expandedBook, "B")
    sidebar.update(from: target, to: .notebook)
    XCTAssertNil(sidebar.expandedBook)
    XCTAssertEqual(sidebar.selection(for: .notebook), .notebook)
  }

  func testDropChoosesDictionaryBeforeResourcesAndRejectsMixedFiles() {
    let archive = URL(fileURLWithPath: "/sample.MDX")
    let resources = URL(fileURLWithPath: "/sample.mdd")
    let list = URL(fileURLWithPath: "/words.csv")
    XCTAssertNil(MainWindow.importSource(for: []))
    XCTAssertEqual(MainWindow.importSource(for: [list]), list)
    XCTAssertEqual(MainWindow.importSource(for: [resources, archive]), archive)
    XCTAssertNil(MainWindow.importSource(for: [list, archive]))
  }
}
