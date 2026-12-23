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
    XCTAssertEqual(store.practice?.cards.count, 1)
    XCTAssertEqual(store.current?["example"], "The river froze.")
    XCTAssertFalse(store.canPerformWordAction(.bookmark))
    store.performWordAction(.bookmark)
    store.reveal()
    try store.answer(.again)
    XCTAssertFalse(store.revealed)
    XCTAssertEqual(store.current?.word.normal, "river")
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.position, 2)
    store.browse()
    XCTAssertEqual(store.selectedWord, "RIVER")
    XCTAssertEqual(store.notebookFilter, 4)
    XCTAssertEqual(store.query, "river")
    store.query = "shore"
    store.start()
    XCTAssertEqual(store.current?.word, "shore")
    XCTAssertTrue(store.current?.book.isEmpty == true)
    store.reveal()
    try store.answer(.again)
    store.browse()
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.count, 2)
    XCTAssertEqual(saved.entries.first, scheduled)
    XCTAssertEqual(saved.personalStars("river"), 4)
    XCTAssertEqual(saved.personalStars("shore"), 4)
    XCTAssertEqual(saved.personalStars("riverbed"), 5)
  }

  func testNotebookRevisitsMissesWithoutBreakingTheStream() throws {
    let words = ["first", "second", "third", "last"].map { NotebookWord(word: $0, stars: 3) }
    let practice = NotebookPractice(words: words, entries: [])
    let now = Date()
    var flow = try XCTUnwrap(StudyStream(entries: practice.cards, now: now))
    var shown: [String] = []
    for i in 0..<6 {
      let item = practice.cards[flow.cursor]
      shown.append(item.word)
      flow.advance(after: item, missed: i == 0, now: now)
    }
    XCTAssertEqual(shown, ["first", "second", "third", "first", "last", "second"])
  }

  @MainActor
  func testEditingNoteDuringReviewPersistsOnlyTheNote() throws {
    let store = Store(folder: folder)
    let original = Entry(book: "Book", data: ["word": "river", "star": "1", "note": "old"])
    let scheduled = try StudyPlan.review(
      original, grade: .good, at: Date(timeIntervalSince1970: 1_600_000_000))
    try store.commit(Library(entries: [scheduled]))
    store.scope = .all
    store.start()
    let run = store.runID
    XCTAssertFalse(store.canRestart)
    let value = "Water flows.\n第二行"
    try store.setNote(value, for: scheduled.id)
    var expected = scheduled
    expected["note"] = value
    XCTAssertEqual(store.current, expected)
    XCTAssertEqual(store.position, 0)
    XCTAssertEqual(store.runID, run)
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().entries, [expected])
    store.browse()
    store.query = "第二行"
    XCTAssertEqual(store.visible, [expected])
    try store.setNote("  ", for: scheduled.id)
    XCTAssertTrue(store.visible.isEmpty)
    XCTAssertNil(try LibraryDatabase(folder: folder).load().entries.first?.data["note"])
  }

  @MainActor
  func testEditingPracticeNoteUsesExactSourceAndKeepsReviewCard() throws {
    let store = Store(folder: folder)
    var word = Entry(book: "First", data: ["word": "river", "note": "first note"])
    word = try StudyPlan.review(word, grade: .good, at: Date(timeIntervalSince1970: 1_700_000_000))
    let other = Entry(book: "Second", data: ["word": "River", "note": "another note"])
    try store.commit(Library(entries: [word, other]))
    store.mark("RIVER", 4)
    store.scope = .notebook
    store.start()
    let context = try XCTUnwrap(store.current)
    XCTAssertEqual(context.id, word.id)
    try store.setNote("updated", for: context.id)
    XCTAssertEqual(store.current?["note"], "updated")
    store.reveal()
    try store.answer(.again)
    XCTAssertEqual(store.current?["note"], "updated")
    XCTAssertThrowsError(try store.setNote("missing", for: UUID()))
    word["note"] = "updated"
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries, [word, other])
    XCTAssertEqual(saved.personalStars("river"), 4)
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
    XCTAssertEqual(store.practice?.cards.count, 1)
    store.reveal()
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
    store.reveal()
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
