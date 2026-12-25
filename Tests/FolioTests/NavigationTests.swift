import Foundation
import SQLite3
import XCTest

@testable import Folio

final class NavigationTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let suite = "FolioTests.navigation." + UUID().uuidString
  private let first = Entry(book: "A", data: ["word": "bank", "group": "I"])
  private let second = Entry(book: "A", data: ["word": "tide", "group": "II"])
  private let unrelated = Entry(book: "A", data: ["word": "tideline", "group": "I"])
  private let foreign = Entry(book: "B", data: ["word": "wind", "group": "III"])

  override func tearDownWithError() throws {
    UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  private func story(_ entries: [Entry]) -> ReadingArticle {
    var text = ""
    var marks = [ReadingMark]()
    for entry in entries {
      if !text.isEmpty { text += " " }
      let range = NSRange(location: text.utf16.count, length: entry.word.utf16.count)
      marks.append(ReadingMark(range: range, entryID: entry.id, word: entry.word))
      text += entry.word
    }
    return ReadingArticle(
      book: entries[0].book, title: "Story", source: "", path: "",
      text: text, styles: [], marks: marks)
  }

  @MainActor private func open() throws -> Store {
    Store(folder: folder, studyDefaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
  }

  @MainActor func testResumeFromAnotherBooksArticleKeepsOriginalChapterCursorAndSchedule() throws {
    let store = try open()
    let a = story([first, second])
    let b = story([foreign])
    try store.commit(Library(entries: [first, second, foreign], articles: [a, b]))
    store.openBook("A", group: "I")
    let run = try XCTUnwrap(store.runID)
    store.openReading(try XCTUnwrap(store.origins(first).first))
    store.showReader("B")
    XCTAssertEqual(store.reading?.articleID, b.id)
    XCTAssertTrue(store.canResumeOrStart)
    XCTAssertFalse(store.isShowingStudy)
    store.reveal()
    try store.answer(.again)
    XCTAssertNil(store.entry(first.id)?.card)
    store.resumeOrStart()
    XCTAssertEqual(store.runID, run)
    XCTAssertTrue(store.isShowingStudy)
    XCTAssertEqual(store.scope, .group("A", "I"))
    XCTAssertEqual(store.current, first)
    XCTAssertFalse(store.revealed)
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.entry(first.id)?.card?.reps, 1)
    XCTAssertNil(store.entry(foreign.id)?.card)
    let copy = try open()
    XCTAssertEqual(copy.scope, .group("A", "I"))
    XCTAssertEqual(copy.current?.id, second.id)
    XCTAssertTrue(copy.isShowingStudy)
  }

  @MainActor func testArticleSearchAcrossChaptersSurvivesAnswerRelaunchAndExit() throws {
    let store = try open()
    let article = story([first, second])
    try store.commit(Library(entries: [unrelated, first, second], articles: [article]))
    store.chooseReadingArticle(article)
    store.showVocabulary(article, selected: first.id)
    store.query = "TIDE"
    XCTAssertEqual(store.visible, [second])
    XCTAssertTrue(store.canStart)
    store.start()
    XCTAssertTrue(store.isShowingStudy)
    XCTAssertEqual(store.current, second)
    store.reveal()
    try store.answer(.good)
    let copy = try open()
    XCTAssertTrue(copy.isShowingStudy)
    XCTAssertEqual(copy.current?.id, second.id)
    XCTAssertEqual(copy.filteredEntries().map(\.id), [second.id])
    XCTAssertEqual(copy.query, "TIDE")
    copy.browse()
    XCTAssertEqual(copy.visible.map(\.id), [second.id])
    copy.clearArticleFilter()
    XCTAssertEqual(copy.visible, [unrelated])
  }

  @MainActor func testUnfilteredArticleDoesNotRollOverToUnrelatedWords() throws {
    let store = try open()
    let article = story([second, first])
    try store.commit(Library(entries: [unrelated, first, second], articles: [article]))
    store.chooseReadingArticle(article)
    store.showVocabulary(article, selected: second.id)
    store.start()
    for entry in [second, first, second, first] {
      XCTAssertEqual(store.current?.id, entry.id)
      store.reveal()
      try store.answer(.good)
    }
    store.openBook("A")
    XCTAssertNil(store.vocabularyArticle)
    XCTAssertEqual(store.current, unrelated)
  }

  @MainActor func testExplicitNavigationLeavesStudyAndReconcilesArticleEdits() throws {
    let store = try open()
    let article = story([first, second])
    try store.commit(Library(entries: [first, second, foreign], articles: [article]))
    store.openBook("B")
    store.showReader("A")
    store.showVocabulary(article, selected: first.id)
    XCTAssertFalse(store.studying)
    XCTAssertFalse(try open().studying)
    store.showReader("A")
    try store.unmark(in: article.id, mark: article.marks[0])
    store.showVocabulary(try XCTUnwrap(store.article(article.id)), selected: nil)
    XCTAssertEqual(store.visible, [second])
    XCTAssertEqual(store.current, second)
    store.selectLibraryScope(.book("B"))
    XCTAssertNil(store.vocabularyArticle)
    XCTAssertEqual(store.visible, [foreign])
  }

  @MainActor func testFailureCannotAdvanceOrUndoUntilWriteSucceeds() throws {
    let store = try open()
    try store.commit(Library(entries: [first, second]))
    store.openBook("A")
    var connection: OpaquePointer?
    XCTAssertEqual(
      sqlite3_open(folder.appending(path: "Library.sqlite").path, &connection), SQLITE_OK)
    defer { sqlite3_close(connection) }
    func reject(_ value: Bool) {
      let sql =
        value
        ? "CREATE TRIGGER reject BEFORE UPDATE ON entries BEGIN SELECT RAISE(ABORT, 'test'); END"
        : "DROP TRIGGER reject"
      XCTAssertEqual(sqlite3_exec(connection, sql, nil, nil, nil), SQLITE_OK)
    }
    store.reveal()
    reject(true)
    XCTAssertThrowsError(try store.answer(.good))
    XCTAssertEqual(store.current, first)
    XCTAssertTrue(store.revealed)
    XCTAssertFalse(store.canUndoAnswer)
    XCTAssertNil(store.nextDue)
    reject(false)
    try store.answer(.good)
    let due = try XCTUnwrap(store.nextDue)
    reject(true)
    XCTAssertThrowsError(try store.undoAnswer())
    XCTAssertEqual(store.current, second)
    XCTAssertTrue(store.canUndoAnswer)
    XCTAssertEqual(store.nextDue, due)
    XCTAssertEqual(try open().current, second)
    reject(false)
    try store.undoAnswer()
    XCTAssertEqual(store.current, first)
    XCTAssertNil(store.nextDue)
    XCTAssertEqual(try open().current, first)
  }

  @MainActor func testFailedStartupKeepsAllWritesDisabled() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let data = Data("broken".utf8)
    let file = folder.appending(path: "Library.json")
    try data.write(to: file)
    let store = try open()
    XCTAssertNotNil(store.error)
    XCTAssertThrowsError(try store.commit(Library(entries: [first])))
    XCTAssertThrowsError(try store.put(second))
    store.mark("wind", 5)
    XCTAssertTrue(store.library.isEmpty)
    XCTAssertEqual(try Data(contentsOf: file), data)
  }

  @MainActor func testReadingIndexTracksRepeatedMarksAndArticleOnlyBooks() throws {
    let store = try open()
    let one = story([first, first])
    let two = story([first, second])
    try store.commit(Library(entries: [first, second], articles: [one]))
    try store.addArticles([two])
    XCTAssertEqual(
      store.origins(first).compactMap(\.markID),
      [one.marks[0].id, one.marks[1].id, two.marks[0].id])
    try store.unmark(in: one.id, mark: one.marks[0])
    XCTAssertEqual(store.origins(first).compactMap(\.markID), [one.marks[1].id, two.marks[0].id])
    store.remove(first)
    store.remove(second)
    XCTAssertTrue(store.origins(first).isEmpty)
    store.openBook("A")
    XCTAssertEqual(store.reading?.articleID, one.id)
    XCTAssertFalse(store.canStart)
    let reopened = try open()
    XCTAssertEqual(reopened.articles(in: "A").map(\.id), [one.id, two.id])
    XCTAssertEqual(reopened.reading?.articleID, one.id)
  }

  @MainActor func testMissingArticleNeverRestoresAsAWholeBookReview() throws {
    let store = try open()
    let article = story([first])
    try store.commit(Library(entries: [first, second], articles: [article]))
    store.showVocabulary(article, selected: first.id)
    store.start()
    XCTAssertTrue(store.studying)
    try LibraryDatabase(folder: folder).replace(with: Library(entries: [first, second]))
    let copy = try open()
    XCTAssertFalse(copy.studying)
    XCTAssertNil(copy.vocabularyArticle)
    XCTAssertEqual(copy.visible, [first, second])
  }

  @MainActor func testPausedArticleDoesNotReplaceANewerLibrarySelectionOnRelaunch() throws {
    let store = try open()
    var bookmarked = first
    bookmarked[.star] = "1"
    let article = story([bookmarked, second])
    try store.commit(Library(entries: [bookmarked, second, unrelated, foreign], articles: [article]))
    store.showVocabulary(article, selected: bookmarked.id)
    store.start()
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.current?.id, second.id)
    store.browse()
    store.clearArticleFilter()
    for row in [unrelated, foreign] {
      store.selectLibraryScope(.book(row.book))
      store.selection = row.id
      let copy = try open()
      XCTAssertFalse(copy.studying)
      XCTAssertEqual(copy.current?.id, row.id)
      XCTAssertEqual(copy.scope, .book(row.book))
      XCTAssertNil(copy.vocabularyArticle)
      XCTAssertEqual(copy.studyDefaults?.string(forKey: "last"), row.id.uuidString)
      XCTAssertEqual(copy.history.location?.articleID, article.id)
      XCTAssertEqual(copy.history.location?.id, second.id)
    }
    let reopened = try open()
    reopened.showVocabulary(article, selected: bookmarked.id)
    reopened.start()
    XCTAssertEqual(reopened.current?.id, second.id)
    XCTAssertEqual(reopened.filteredEntries().map(\.id), [bookmarked.id, second.id])
  }
}
