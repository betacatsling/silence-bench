import FSRS
import Foundation
import XCTest

@testable import Folio

final class ProgressTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  private func entry(_ word: String, book: String = "Coast", group: String = "A") -> Entry {
    Entry(book: book, data: ["word": word, "group": group])
  }

  func testStagesAndScheduleStayWithinEachBook() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var entries = [
      entry("tide"), entry("shore"), entry("tide", group: "B"),
      entry("ebb", group: ""), entry("tide", book: "Other"), entry("new"),
    ]
    entries[0].card = Card(due: now, reps: 1, state: .learning)
    entries[1].card = Card(due: now.addingTimeInterval(80), reps: 9, state: .review)
    entries[2].card = Card(due: now.addingTimeInterval(10), reps: 4, state: .relearning)
    entries[4].card = Card(due: now.addingTimeInterval(-10), reps: 1, state: .learning)
    entries[5].card = Card(due: now)
    let index = LibraryIndex(entries: entries, now: now)
    XCTAssertEqual(index.progress("Coast"), StudyProgress(studied: 3, total: 5))
    XCTAssertEqual(index.progress("Coast", group: "A"), StudyProgress(studied: 2, total: 3))
    XCTAssertEqual(index.progress("Other"), StudyProgress(studied: 1, total: 1))
    let stats = index.breakdown("Coast", entries: entries, now: now)
    XCTAssertEqual(stats.ungrouped, StudyProgress(studied: 0, total: 1))
    XCTAssertEqual(stats.learning, 2)
    XCTAssertEqual(stats.reviewing, 1)
    XCTAssertEqual(stats.due, 1)
    XCTAssertEqual(stats.nextReview, now.addingTimeInterval(10))
    let later = index.breakdown("Coast", entries: entries, now: now.addingTimeInterval(80))
    XCTAssertEqual(later.due, 3)
    XCTAssertNil(later.nextReview)
    XCTAssertEqual(index.progress("Missing").fraction, 0)
  }

  @MainActor
  func testFirstAnswerRetryUndoAndRestart() throws {
    let store = Store(folder: folder)
    try store.commit(Library(entries: [entry("tide"), entry("shore", group: "B")]))
    store.scope = .book("Coast")
    store.query = "tide"
    store.start()
    XCTAssertEqual(store.progress("Coast"), StudyProgress(studied: 0, total: 2))
    store.reveal()
    try store.answer(.again)
    XCTAssertEqual(store.progress("Coast", group: "A").studied, 1)
    XCTAssertEqual(store.progress("Coast").fraction, 0.5)
    try store.undoAnswer()
    XCTAssertEqual(store.progress("Coast").studied, 0)
    XCTAssertEqual(store.progress("Coast", group: "A").studied, 0)
    try store.answer(.good)
    store.reveal()
    try store.answer(.again)
    XCTAssertEqual(store.progress("Coast").studied, 1)
    XCTAssertEqual(store.current?.card?.reps, 1)
    store.reveal()
    try store.answer(.good, at: try XCTUnwrap(store.current?.card?.due))
    XCTAssertEqual(store.current?.card?.reps, 2)
    XCTAssertEqual(store.progress("Coast").studied, 1)
    XCTAssertEqual(store.breakdown("Coast").reviewing, 1)
    try store.undoAnswer()
    XCTAssertEqual(store.breakdown("Coast").learning, 1)
    let reopened = Store(folder: folder)
    XCTAssertEqual(reopened.progress("Coast"), StudyProgress(studied: 1, total: 2))
  }

  @MainActor
  func testNotebookAndStructuralChanges() throws {
    let store = Store(folder: folder)
    let a = entry("tide")
    let b = entry("tide", book: "Other")
    try store.commit(Library(entries: [a, b]))
    store.mark(a.word, 4)
    store.star(a)
    store.scope = .notebook
    store.start()
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.progress("Coast").studied, 0)
    store.browse()
    store.openBook("Coast")
    store.reveal()
    try store.answer(.good)
    store.browse()
    XCTAssertEqual(store.progressBook, "Coast")
    XCTAssertEqual(store.progress("Other").studied, 0)
    try store.renameBook("Coast", to: "Sea")
    XCTAssertEqual(store.progressBook, "Sea")
    XCTAssertEqual(store.progress("Sea").studied, 1)
    XCTAssertEqual(store.progress("Coast").total, 0)
    try store.put(entry("wave", book: "Sea"))
    XCTAssertEqual(store.progress("Sea").remaining, 1)
    store.remove(try XCTUnwrap(store.entry(a.id)))
    XCTAssertEqual(store.progress("Sea"), StudyProgress(studied: 0, total: 1))
  }

  func testPercentDoesNotRoundToZeroOrCompletion() {
    XCTAssertEqual(StudyProgress(studied: 1, total: 10000).percentage, "<0.1%")
    XCTAssertEqual(StudyProgress(studied: 9999, total: 10000).percentage, ">99.9%")
    XCTAssertEqual(StudyProgress(studied: 6, total: 1535).fraction, 6.0 / 1535.0, accuracy: 0.00001)
  }
}
