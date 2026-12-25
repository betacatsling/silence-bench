import FSRS
import Foundation
import XCTest

@testable import Folio

final class IncrementalIndexTests: XCTestCase {
  func testIncrementalCardsMatchRebuildIncludingTiesEditsAndTimeReversal() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var rows: [Entry] = []
    var index = LibraryIndex(entries: [], now: start)
    for i in 0..<90 {
      let now = start.addingTimeInterval(Double(i % 7))
      let book = i.isMultiple(of: 3) ? "A" : "B"
      let offset = Double((i * 17) % 11)
      let entry = Entry(
        book: book,
        data: [
          "word": "Café \(i % 13)", "group": "Unit \(i % 4)",
          "star": i.isMultiple(of: 5) ? "1" : "0", "meaning": "岸边 🌊",
        ],
        card: i.isMultiple(of: 4)
          ? nil
          : Card(
            due: start.addingTimeInterval(offset), state: i.isMultiple(of: 2) ? .review : .learning)
      )
      rows.append(entry)
      index.append(entry, now: now)
      if i.isMultiple(of: 5) {
        let at = i / 2
        let old = rows[at]
        rows[at][.word] = "bay"
        rows[at][.star] = "0"
        rows[at].card = nil
        index.update(at: at, from: old, to: rows[at], now: now)
      }
      let rebuilt = LibraryIndex(entries: rows, now: now)
      XCTAssertEqual(index.totals, rebuilt.totals)
      XCTAssertEqual(index.nextDue, rebuilt.nextDue)
      XCTAssertEqual(index.books, rebuilt.books)
      XCTAssertEqual(index.groups, rebuilt.groups)
      for name in index.books {
        XCTAssertEqual(index.bookCounts(name), rebuilt.bookCounts(name))
        let expected = rows.filter { $0.book == name && $0.word == entry.word }
        XCTAssertEqual(
          index.uniqueEntry(entry.word, book: name, in: rows),
          expected.count == 1 ? expected.first : nil)
      }
      for scope in [Scope.all, .book(book), .group(book, entry[.group]), .stars, .due] {
        let query = ["CAFE\u{301}", "岸边 🌊", "bay", ""][i % 4]
        XCTAssertEqual(
          index.matching(rows, scope: scope, query: query, now: now),
          rebuilt.matching(rows, scope: scope, query: query, now: now))
      }
    }
  }

  func testSearchMatchesCanonicalUnicodeWithinAFieldOnly() {
    let entry = Entry(book: "A", data: ["word": "Café", "meaning": "sea"])
    let index = LibraryIndex(entries: [entry])
    func search(_ query: String) -> [Entry] {
      index.matching([entry], scope: .all, query: query, now: Date())
    }
    XCTAssertEqual(search("CAFE\u{301}"), [entry])
    XCTAssertEqual(search("SEA"), [entry])
    XCTAssertTrue(search("Café sea").isEmpty)
    XCTAssertTrue(search("sea Café").isEmpty)
  }
}
