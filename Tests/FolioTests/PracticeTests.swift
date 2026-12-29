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
  func testNotebookAlwaysKeepsStartDisabledButAllowsWordActions() throws {
    let store = Store(folder: folder)
    store.selectLibraryScope(.notebook)
    XCTAssertFalse(store.canStart)
    store.start()
    XCTAssertFalse(store.studying)
    store.mark("river", 4)
    XCTAssertFalse(store.canStart)
    XCTAssertTrue(store.canPerformWordAction(.copyWord))
    XCTAssertTrue(store.canPerformWordAction(.readWord))
    XCTAssertFalse(store.canPerformWordAction(.addToNotebook))
    store.notebookFilter = 3
    XCTAssertFalse(store.canStart)
    XCTAssertNil(store.selectedWord)
    store.notebookFilter = 4
    store.query = "no match"
    XCTAssertFalse(store.canStart)
    store.query = " RIV "
    XCTAssertEqual(store.selectedWord, "river")
    XCTAssertFalse(store.canStart)
    store.mark("river", 0)
    XCTAssertFalse(store.canStart)
    XCTAssertNil(store.selectedWord)
  }

  @MainActor
  func testNotebookFiltersNeverScheduleOrCreateEntries() throws {
    let store = Store(folder: folder)
    let due = Date(timeIntervalSince1970: 1_800_000_000)
    let word = Entry(book: "Example", data: ["word": "river", "example": "The river froze."])
    let scheduled = try StudyPlan.review(word, grade: .good, at: due)
    try store.commit(Library(entries: [scheduled, Entry(book: "Other", data: ["word": "River"])]))
    store.mark("RIVER", 4)
    store.mark("shore", 4)
    store.mark("riverbed", 5)
    store.selectLibraryScope(.notebook)
    store.notebookFilter = 4
    store.query = "river"
    store.start()
    XCTAssertFalse(store.studying)
    XCTAssertFalse(store.canPerformWordAction(.addToNotebook))
    store.performWordAction(.addToNotebook)
    store.reveal()
    try store.answer(.again)
    XCTAssertEqual(store.position, 0)
    XCTAssertEqual(store.selectedWord, "RIVER")
    XCTAssertEqual(store.notebookFilter, 4)
    XCTAssertEqual(store.query, "river")
    store.query = "shore"
    store.start()
    XCTAssertEqual(store.selectedWord, "shore")
    XCTAssertFalse(store.studying)
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.count, 2)
    XCTAssertEqual(saved.entries.first, scheduled)
    XCTAssertEqual(saved.personalStars("river"), 4)
    XCTAssertEqual(saved.personalStars("shore"), 4)
    XCTAssertEqual(saved.personalStars("riverbed"), 5)
  }

  func testBookRevisitsMissesWithoutBreakingTheStream() throws {
    let cards = ["first", "second", "third", "last"].map { Entry(book: "A", data: ["word": $0]) }
    let now = Date()
    var flow = try XCTUnwrap(StudyStream(entries: cards, now: now))
    var shown: [String] = []
    for i in 0..<6 {
      let item = cards[flow.cursor]
      shown.append(item.word)
      flow.advance(after: item, missed: i == 0, now: now)
    }
    XCTAssertEqual(shown, ["first", "second", "third", "first", "last", "second"])
  }

  @MainActor
  func testEditingNoteDuringReviewPersistsOnlyTheNote() throws {
    let store = Store(folder: folder)
    let original = Entry(book: "Book", data: ["word": "river", "note": "old"])
    let scheduled = try StudyPlan.review(
      original, grade: .good, at: Date(timeIntervalSince1970: 1_600_000_000))
    try store.commit(Library(entries: [scheduled]))
    store.openBook("Book")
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
  func testEditingBookNoteUsesExactSourceAndKeepsReviewCard() throws {
    let store = Store(folder: folder)
    var word = Entry(book: "First", data: ["word": "river", "note": "first note"])
    word = try StudyPlan.review(word, grade: .good, at: Date(timeIntervalSince1970: 1_700_000_000))
    let other = Entry(book: "Second", data: ["word": "River", "note": "another note"])
    try store.commit(Library(entries: [word, other]))
    store.mark("RIVER", 4)
    store.openBook("First")
    let context = try XCTUnwrap(store.current)
    XCTAssertEqual(context.id, word.id)
    try store.setNote("updated", for: context.id)
    XCTAssertEqual(store.current?["note"], "updated")
    XCTAssertEqual(store.current?.card, word.card)
    store.reveal()
    try store.answer(.again)
    XCTAssertEqual(store.current?.card?.reps, 2)
    XCTAssertEqual(store.current?["note"], "updated")
    try store.undoAnswer()
    XCTAssertThrowsError(try store.setNote("missing", for: UUID()))
    word["note"] = "updated"
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries, [word, other])
    XCTAssertEqual(saved.personalStars("river"), 4)
  }

  @MainActor
  func testRemovingRatingDoesNotAffectBookStudy() throws {
    let store = Store(folder: folder)
    let entry = Entry(book: "Book", data: ["word": "sea"])
    try store.commit(Library(entries: [entry]))
    store.mark("sea", 5)
    store.openBook("Book")
    store.mark("sea", 0)
    XCTAssertEqual(store.current, entry)
    XCTAssertTrue(store.studying)
    XCTAssertEqual(store.library.personalStars("sea"), 0)
  }

  @MainActor
  func testOnlyBooksAndChaptersCanStartEvenWithPopulatedLists() throws {
    let store = Store(folder: folder)
    let word = Entry(book: "Book", data: ["word": "sea", "group": "A"])
    let due = try StudyPlan.review(word, grade: .again, at: Date().addingTimeInterval(-300))
    try store.commit(Library(entries: [due]))
    store.mark("sea", 4)
    for scope in [Scope.all, .due, .notebook] {
      store.selectLibraryScope(scope)
      XCTAssertEqual(store.selectedWord, "sea")
      XCTAssertFalse(store.canStart)
      store.start()
      XCTAssertFalse(store.studying)
      XCTAssertEqual(store.selectedWord, "sea")
    }
    for scope in [Scope.book("Book"), .group("Book", "A")] {
      store.selectLibraryScope(scope)
      XCTAssertTrue(store.canStart)
      store.start()
      XCTAssertTrue(store.studying)
      XCTAssertEqual(store.current, due)
      store.browse()
      store.query = "unmatched"
      XCTAssertFalse(store.canStart)
    }
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().entries, [due])
  }

  @MainActor
  func testLegacyGlobalSessionRestoresBrowsingOnly() throws {
    let suite = "FolioTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = Store(folder: folder)
    let entry = Entry(book: "Book", data: ["word": "sea"])
    let due = try StudyPlan.review(entry, grade: .again, at: Date().addingTimeInterval(-300))
    try store.commit(Library(entries: [due]))
    store.mark("sea", 4)
    defaults.set("Book", forKey: "studyBook")
    for scope in [Scope.all, .stars, .due, .notebook] {
      let saved = StudyLocation(
        scope: scope, query: "sea", filter: 4, id: entry.id,
        notebookWord: "sea", active: true)
      defaults.set(try JSONEncoder().encode(saved), forKey: "studyLocation")
      let copy = Store(folder: folder, studyDefaults: defaults)
      XCTAssertEqual(copy.scope, scope == .stars ? .notebook : scope)
      XCTAssertEqual(copy.selectedWord, "sea")
      XCTAssertFalse(copy.studying)
      XCTAssertFalse(copy.canStart)
    }
  }

  @MainActor
  func testRegularReviewSurvivesNotebookSaveAndDoubleStart() throws {
    let store = Store(folder: folder)
    let entry = Entry(book: "Example", data: ["word": "tide"])
    try store.commit(Library(entries: [entry]))
    store.openBook("Example")
    let run = store.runID
    store.start()
    XCTAssertEqual(store.runID, run)
    store.reveal()
    try store.answer(.good)
    try store.answer(.again)
    store.browse()
    store.performWordAction(.addToNotebook)
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.first?.card?.reps, 1)
    XCTAssertEqual(saved.personalStars(entry.word), 1)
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
