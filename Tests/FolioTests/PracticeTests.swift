import Foundation
import XCTest

@testable import Folio

final class PracticeTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  @MainActor
  func testEmptyNotebookAndNoResultsKeepStartDisabled() throws {
    let store = Store(folder: folder)
    store.scope = .notebook
    XCTAssertFalse(store.canStart)
    store.start()
    XCTAssertFalse(store.studying)
    store.mark("river", 4)
    XCTAssertTrue(store.canStart)
    XCTAssertTrue(store.canPerformWordAction(.copyWord))
    XCTAssertTrue(store.canPerformWordAction(.readWord))
    XCTAssertFalse(store.canPerformWordAction(.bookmark))
    store.notebookFilter = 3
    XCTAssertFalse(store.canStart)
    XCTAssertNil(store.selectedWord)
    store.notebookFilter = 4
    store.query = "no match"
    XCTAssertFalse(store.canStart)
    store.query = " RIV "
    XCTAssertEqual(store.selectedWord, "river")
    XCTAssertTrue(store.canStart)
    store.mark("river", 0)
    XCTAssertFalse(store.canStart)
    XCTAssertNil(store.selectedWord)
  }

  @MainActor
  func testNotebookFiltersAndRetryNeverScheduleOrCreateEntries() throws {
    let store = Store(folder: folder)
    let due = Date(timeIntervalSince1970: 1_800_000_000)
    let word = Entry(book: "Example", data: ["word": "river", "example": "The river froze."])
    let scheduled = try StudyPlan.review(word, grade: .good, at: due)
    try store.commit(Library(entries: [scheduled, Entry(book: "Other", data: ["word": "River"])]))
    store.mark("RIVER", 4)
    store.mark("shore", 4)
    store.mark("riverbed", 5)
    store.scope = .notebook
    store.notebookFilter = 4
    store.query = "river"
    store.start()
    XCTAssertEqual(store.sessionCount, 1)
    XCTAssertEqual(store.current?["example"], "The river froze.")
    XCTAssertFalse(store.canPerformWordAction(.bookmark))
    store.performWordAction(.bookmark)
    try store.answer(.again)
    XCTAssertNil(store.current)
    XCTAssertEqual(store.practice?.missed.count, 1)
    store.continuePractice(repeatMisses: true)
    XCTAssertEqual(store.current?.word.normal, "river")
    try store.answer(.good)
    XCTAssertEqual(store.practice?.missed.count, 0)
    store.browse()
    XCTAssertEqual(store.selectedWord, "RIVER")
    XCTAssertEqual(store.notebookFilter, 4)
    XCTAssertEqual(store.query, "river")
    store.query = "shore"
    store.start()
    XCTAssertEqual(store.current?.word, "shore")
    XCTAssertTrue(store.current?.book.isEmpty == true)
    try store.answer(.again)
    store.browse()
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.count, 2)
    XCTAssertEqual(saved.entries.first, scheduled)
    XCTAssertEqual(saved.personalStars("river"), 4)
    XCTAssertEqual(saved.personalStars("shore"), 4)
    XCTAssertEqual(saved.personalStars("riverbed"), 5)
  }

  func testNotebookBatchKeepsUnseenWordsDuringRetry() {
    let words = ["first", "second", "third", "last"].map { NotebookWord(word: $0, stars: 3) }
    var round = NotebookPractice(words: words, entries: [], limit: 2)
    XCTAssertEqual(round.cards.map(\.word), ["first", "second"])
    round.recordMiss(at: 1)
    round.repeatMisses()
    XCTAssertEqual(round.cards.map(\.word), ["second"])
    XCTAssertEqual(round.remainingCount, 2)
    round.nextBatch()
    XCTAssertEqual(round.cards.map(\.word), ["third", "last"])
    XCTAssertEqual(round.remainingCount, 0)
    XCTAssertTrue(round.missed.isEmpty)
  }

  @MainActor
  func testRemovingRatingDuringPracticeKeepsCurrentCardStable() throws {
    let store = Store(folder: folder)
    store.mark("sea", 5)
    store.scope = .notebook
    store.start()
    let id = try XCTUnwrap(store.current?.id)
    store.mark("sea", 0)
    XCTAssertEqual(store.current?.id, id)
    XCTAssertEqual(store.sessionCount, 1)
    try store.answer(.good)
    store.browse()
    XCTAssertFalse(store.canStart)
    XCTAssertTrue(store.library.entries.isEmpty)
    XCTAssertEqual(store.library.personalStars("sea"), 0)
  }

  @MainActor
  func testRegularReviewSurvivesStaleBookmarkAndDoubleStart() throws {
    let store = Store(folder: folder)
    let entry = Entry(book: "Example", data: ["word": "tide"])
    try store.commit(Library(entries: [entry]))
    store.scope = .all
    store.start()
    let run = store.runID
    store.start()
    XCTAssertEqual(store.runID, run)
    try store.answer(.good)
    try store.answer(.again)
    store.browse()
    store.star(entry)
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.first?.card?.reps, 1)
    XCTAssertTrue(saved.entries.first?.starred == true)
    XCTAssertNil(store.practice)
  }

  @MainActor
  func testBookRemovalWritesRecoverableBackupToSameLibrary() throws {
    let store = Store(folder: folder)
    let entry = Entry(book: "Example", data: ["word": "tide"])
    try store.commit(Library(entries: [entry]))
    store.mark("tide", 3)
    store.removeBook(entry.book)
    let files = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    let url = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("BeforeRemoval-") })
    let old = try Library.read(url)
    XCTAssertEqual(old.entries, [entry])
    XCTAssertEqual(old.personalStars("tide"), 3)
    XCTAssertTrue(store.library.entries.isEmpty)
    XCTAssertEqual(store.library.personalStars("tide"), 3)
  }
}
