import Foundation
import XCTest

@testable import Folio

final class ContinuousStudyTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  // FSRS converts dates via Unix seconds. Start on a whole second for exact comparisons.
  private let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  private func word(_ name: String, book: String = "Book", group: String = "A") -> Entry {
    Entry(book: book, data: ["word": name, "group": group, "meaning": "answer"])
  }

  @MainActor
  func testBothGradesRequireRevealEvenAcrossOldBatchBoundary() throws {
    let store = Store(folder: folder)
    let entries = (0..<47).map { word("w\($0)") }
    try store.commit(Library(entries: entries))
    store.openBook("Book")
    let run = store.runID
    for (offset, entry) in entries.enumerated() {
      XCTAssertEqual(store.current, entry)
      XCTAssertFalse(store.revealed)
      try store.answer(.again)
      try store.answer(.good)
      XCTAssertEqual(store.position, offset)
      XCTAssertEqual(store.current, entry)
      store.reveal()
      try store.answer(.good, at: now)
      XCTAssertEqual(store.runID, run)
    }
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertTrue(saved.entries.allSatisfy { $0.card?.reps == 1 })
    XCTAssertEqual(store.current?.id, entries.first?.id)
    for _ in 0..<60 {
      store.reveal()
      try store.answer(.good, at: now)
    }
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().entries, saved.entries)
  }

  @MainActor
  func testMissReturnsAfterTwoWordsAndEarlyRetryDoesNotInflateFSRS() throws {
    let store = Store(folder: folder)
    let rows = (1...8).map { word("word\($0)") }
    try store.commit(Library(entries: rows))
    store.openBook("Book")
    store.reveal()
    try store.answer(.again, at: now)
    for i in 1...2 {
      XCTAssertEqual(store.current, rows[i])
      store.reveal()
      try store.answer(.good, at: now)
    }
    let missed = try XCTUnwrap(store.current)
    XCTAssertEqual(missed.id, rows[0].id)
    XCTAssertEqual(missed.card?.due, now.addingTimeInterval(60))
    XCTAssertFalse(store.revealed)
    store.reveal()
    try store.answer(.good, at: now.addingTimeInterval(12))
    XCTAssertEqual(store.library.entries[0], missed)
    XCTAssertEqual(store.current, rows[3])
    store.reveal()
    try store.answer(.good, at: now.addingTimeInterval(61))
    XCTAssertEqual(store.current?.id, missed.id)
    store.reveal()
    try store.answer(.good, at: now.addingTimeInterval(62))
    XCTAssertEqual(store.library.entries[0].card?.reps, 2)
  }

  @MainActor
  func testUndoPreservesOtherEditsAndRestoresSchedulingAndCursor() throws {
    let store = Store(folder: folder)
    let due = try StudyPlan.review(word("old"), grade: .again, at: now.addingTimeInterval(-90))
    let fresh = word("new")
    try store.commit(Library(entries: [due, fresh]))
    store.openBook("Book")
    store.reveal()
    try store.answer(.good)
    XCTAssertEqual(store.current, fresh)
    store.addToNotebook(due.word, excerpt: store.notebookSource(due))
    try store.setNote("keep", for: due.id)
    try store.undoAnswer()
    XCTAssertTrue(store.revealed)
    XCTAssertFalse(store.canUndoAnswer)
    XCTAssertEqual(store.current?.card, due.card)
    XCTAssertEqual(store.current?["note"], "keep")
    XCTAssertEqual(store.library.personalStars(due.word), 1)
    try store.answer(.good)
    store.reveal()
    try store.answer(.again)
    try store.undoAnswer()
    XCTAssertEqual(store.current, fresh)
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertNil(saved.entries[1].card)
    XCTAssertEqual(saved.entries[0]["note"], "keep")
  }

  @MainActor
  func testChapterRolloverStaysInBookAndSearchStaysScoped() throws {
    let store = Store(folder: folder)
    let due = try StudyPlan.review(word("older"), grade: .again, at: now.addingTimeInterval(-300))
    let a = word("one")
    let b = word("two", group: "B")
    let c = word("three", group: "C")
    let other = word("other", book: "Other")
    try store.commit(Library(entries: [other, a, due, b, c]))
    store.openBook("Book", group: "B")
    for e in [due, b, c, a] {
      XCTAssertEqual(e, store.current)
      store.reveal()
      try store.answer(.good, at: now)
    }
    XCTAssertNil(store.library.entries[0].card)
    store.browse()
    store.query = "two"
    store.start()
    for _ in 0..<4 {
      XCTAssertEqual(store.current?.id, b.id)
      store.reveal()
      try store.answer(.good, at: now)
    }
    XCTAssertEqual(store.library.entries[3].card?.reps, 1)
  }

  @MainActor
  func testResumeRestoresOnlyTheFrontAndRespectsExitToLibrary() throws {
    let suite = "FolioTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(1, forKey: "batch")
    let store = Store(folder: folder, studyDefaults: defaults)
    let entries = (0..<9).map { word("card\($0)") }
    try store.commit(Library(entries: entries))
    store.openBook("Book", group: "A")
    store.reveal()
    try store.answer(.good)
    store.reveal()
    let reopened = Store(folder: folder, studyDefaults: defaults)
    XCTAssertTrue(reopened.studying)
    XCTAssertEqual(reopened.current, entries[1])
    XCTAssertFalse(reopened.revealed)
    reopened.browse()
    let library = Store(folder: folder, studyDefaults: defaults)
    XCTAssertFalse(library.studying)
    library.start()
    XCTAssertEqual(library.current, entries[1])
  }

  @MainActor
  func testBookPicksUpNewlyDueWithoutChangingVisibleCard() throws {
    let store = Store(folder: folder)
    let old = try StudyPlan.review(word("due"), grade: .again, at: now.addingTimeInterval(-120))
    let soon = try StudyPlan.review(word("soon"), grade: .again, at: now)
    try store.commit(Library(entries: [word("unseen"), soon, old]))
    store.openBook("Book")
    store.tick()
    XCTAssertEqual(store.current, old)
    store.reveal()
    try store.answer(.good, at: now.addingTimeInterval(61))
    // Inside a book, a new word is interleaved between due reviews.
    XCTAssertEqual(store.current?.word, "unseen")
    XCTAssertNil(store.library.entries[0].card)
    store.reveal()
    try store.answer(.good, at: now.addingTimeInterval(62))
    XCTAssertEqual(store.current, soon)
    XCTAssertFalse(store.revealed)
  }

  func testAllMissesStillIntroduceOtherWordsAndNoEmptyStream() throws {
    XCTAssertNil(StudyStream(entries: [], now: now))
    let entries = (0..<38).map { word("item\($0)") }
    var flow = try XCTUnwrap(StudyStream(entries: entries, now: now))
    var seen = Set<UUID>()
    for _ in 0..<250 {
      let entry = entries[flow.cursor]
      seen.insert(flow.id)
      flow.advance(after: entry, missed: true, now: now)
      XCTAssertNotEqual(flow.id, entry.id)
    }
    XCTAssertEqual(seen.count, entries.count)
  }
  @MainActor
  func testSameSpellingKeepsEachSourceAndAllCustomFields() throws {
    let store = Store(folder: folder)
    let keys = [
      "meaning", "definition", "source", "scene", "example", "translation", "note",
      "原文路径", "再读一处", "另例（自拟）", "同形对读",
    ]
    let entries = ["A", "B"].map { chapter in
      var entry = word("spring", group: chapter)
      for key in keys { entry[key] = chapter + "-" + key }
      return entry
    }
    try store.commit(Library(entries: entries))
    store.openBook("Book")
    for original in entries {
      XCTAssertEqual(store.current?.id, original.id)
      store.reveal()
      XCTAssertEqual(store.current?.data, original.data)
      try store.answer(.good)
    }
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.map(\.data), entries.map(\.data))
  }
}
