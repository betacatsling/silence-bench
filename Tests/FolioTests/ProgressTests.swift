import FSRS
import Foundation
import XCTest

@testable import Folio

final class ProgressTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  private func entry(_ word: String, book: String = "Coast", group: String = "A") -> Entry {
    Entry(book: book, data: ["word": word, "group": group])
  }

  func testDueDatesMoveIndependentlyOfMastery() {
    var rows = [
      entry("tide"), entry("ebb"), entry("sea", group: "B"),
      entry("tide", book: "Other"), entry("new"),
    ]
    rows[0].card = Card(due: now, reps: 1, state: .learning)
    rows[1].card = Card(due: now.addingTimeInterval(80), reps: 9, state: .review)
    rows[2].card = Card(due: now.addingTimeInterval(10), reps: 4, state: .relearning)
    rows[3].card = Card(due: now.addingTimeInterval(10), reps: 2, state: .review)
    var index = LibraryIndex(entries: rows, now: now)
    XCTAssertEqual(index.bookCounts("Coast"), BookCounts(mastered: 1, due: 1))
    XCTAssertEqual(index.bookCounts("Other"), BookCounts(mastered: 1, due: 0))
    XCTAssertEqual(index.bookCounts("Empty"), BookCounts())
    XCTAssertEqual(index.nextDue, now.addingTimeInterval(10))
    index.advance(to: now.addingTimeInterval(10))
    XCTAssertEqual(index.bookCounts("Coast"), BookCounts(mastered: 1, due: 2))
    XCTAssertEqual(index.bookCounts("Other"), BookCounts(mastered: 1, due: 1))
    XCTAssertEqual(index.totals[.due], 3)
    XCTAssertEqual(index.nextDue, now.addingTimeInterval(80))
    index.advance(to: now.addingTimeInterval(80))
    XCTAssertNil(index.nextDue)
    XCTAssertEqual(index.totals[.due], 4)
    index.advance(to: now.addingTimeInterval(-1))
    XCTAssertEqual(index.totals[.due], 0)
    XCTAssertEqual(index.bookCounts("Coast"), BookCounts(mastered: 1, due: 0))
    XCTAssertEqual(index.nextDue, now)
  }

  func testIncrementalScheduleMatchesRebuildWithDuplicateDates() {
    var rows = [entry("tide"), entry("shore"), entry("tide", book: "Other")]
    var index = LibraryIndex(entries: rows, now: now)
    for (i, state) in [
      (0, CardState.review), (2, .learning), (1, .review),
      (0, .relearning), (1, .learning), (2, .review),
    ] {
      let old = rows[i]
      let due = i == 1 && state == .learning ? now.addingTimeInterval(60) : now
      rows[i].card = Card(due: due, reps: 3, state: state)
      index.update(at: i, from: old, to: rows[i], now: now)
      let rebuilt = LibraryIndex(entries: rows, now: now)
      for book in index.books {
        XCTAssertEqual(index.bookCounts(book), rebuilt.bookCounts(book))
      }
      XCTAssertEqual(index.nextDue, rebuilt.nextDue)
      XCTAssertEqual(index.totals[.due], rebuilt.totals[.due])
    }
  }

  @MainActor
  func testInitialLearningGraduationAndUndo() throws {
    let store = Store(folder: folder)
    try store.commit(Library(entries: [entry("tide")]))
    store.openBook("Coast")
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.bookCounts("Coast"), BookCounts())
    store.reveal()
    try store.answer(.good, at: try XCTUnwrap(store.current?.card?.due))
    XCTAssertEqual(store.bookCounts("Coast"), BookCounts(mastered: 1, due: 0))
    try store.undoAnswer()
    XCTAssertEqual(store.bookCounts("Coast"), BookCounts())
    store.reveal()
    try store.answer(.good, at: try XCTUnwrap(store.current?.card?.due))
    XCTAssertEqual(Store(folder: folder).bookCounts("Coast"), BookCounts(mastered: 1, due: 0))
  }

  @MainActor
  func testDueReviewLapseUndoAndRename() throws {
    let store = Store(folder: folder)
    var old = entry("tide", group: "B")
    old.card = Card(
      due: Date().addingTimeInterval(-60), stability: 5, difficulty: 5, scheduledDays: 3,
      reps: 3, state: .review, lastReview: Date().addingTimeInterval(-259200))
    try store.commit(Library(entries: [old, entry("shore"), entry("tide", book: "Other")]))
    store.scope = .group("Coast", "A")
    store.query = "shore"
    let expected = BookCounts(mastered: 1, due: 1)
    XCTAssertEqual(store.bookCounts("Coast"), expected)
    store.mark(old.word, 4)
    store.scope = .notebook
    store.start()
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.bookCounts("Coast"), expected)
    store.browse()
    store.openBook("Coast")
    store.reveal()
    try store.answer(.again)
    XCTAssertEqual(store.bookCounts("Coast"), BookCounts())
    try store.undoAnswer()
    XCTAssertEqual(store.bookCounts("Coast"), expected)
    store.browse()
    try store.renameBook("Coast", to: "Sea")
    XCTAssertEqual(store.bookCounts("Coast"), BookCounts())
    XCTAssertEqual(Store(folder: folder).bookCounts("Sea"), expected)
    XCTAssertEqual(store.bookCounts("Other"), BookCounts())
    store.remove(try XCTUnwrap(store.entry(old.id)))
    XCTAssertEqual(store.bookCounts("Sea"), BookCounts())
  }
}
