import FSRS
import Foundation
import SQLite3
import XCTest

@testable import Folio

final class ReadingTests: XCTestCase {
  let folder = URL.temporaryDirectory.appending(
    path: UUID().uuidString, directoryHint: .isDirectory)
  override func setUpWithError() throws {
    try FileManager.default.createDirectory(
      at: folder.appending(path: "Vocabulary"), withIntermediateDirectories: true)
  }
  override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

  func sample() throws -> (ReadingArticle, [Entry]) {
    let file = folder.appending(path: "Story.md")
    try """
    # River
    ## On shore
    **A**　🌿 We're walking along the bank.
    ## Home
    **B**　🌿 We're walking along the bank.
    **B**　🌿 We're walking along the bank.
    """.write(to: file, atomically: true, encoding: .utf8)
    let rows = [("walk", "**walking** along"), ("walk along", "**walking along**")].map {
      Entry(
        book: "A",
        data: [
          "word": $0.0, "example": $0.1, "原文路径": "../Story.md", "scene": "Home", "note": "mine",
        ])
    }
    let result = try ReadingImport.linked(
      book: "A", entries: rows, folder: folder.appending(path: "Vocabulary"), excluding: [])
    return (try XCTUnwrap(result.first), rows)
  }

  func testSceneVariantsOverlapAndUTF16() throws {
    let (a, entries) = try sample()
    XCTAssertEqual(a.marks.count, 4)
    XCTAssertEqual(a.cardIDs, entries.map(\.id))
    XCTAssertEqual(
      a.marks.map { a.string($0.range) }, ["walking", "walking along", "walking", "walking along"])
    for mark in a.marks {
      XCTAssertEqual(a.scene(at: mark.range.location), "Home")
      XCTAssertTrue(a.example(for: mark).contains("🌿"))
    }
    var invalid = a
    invalid.marks[0].range = NSRange(location: Int.max, length: 9)
    XCTAssertThrowsError(try Library(entries: entries, articles: [invalid]).validateReading())
    XCTAssertThrowsError(try Library(entries: [], articles: [a]).validateReading())
  }

  @MainActor func testAddLinksAndPreservesExistingProgress() throws {
    let (a, rows) = try sample()
    let s = Store(folder: folder)
    var existing = Entry(book: "A", data: ["word": "bank", "note": "original"])
    existing = try StudyPlan.review(existing, grade: .good, at: Date())
    try s.commit(Library(entries: [existing] + rows, articles: [a]))
    let bank = ReadingMark(range: (a.text as NSString).range(of: "bank"), word: "bank")
    try s.highlight(in: a.id, mark: bank)
    try s.highlight(in: a.id, mark: bank)
    XCTAssertEqual(s.library.entries.count, 3)
    XCTAssertEqual(s.entry(existing.id), existing)
    XCTAssertEqual(s.origins(existing).count, 1)
    let mark = ReadingMark(
      range: (a.text as NSString).range(of: "along the bank"), word: "along the bank")
    try s.highlight(in: a.id, mark: mark)
    XCTAssertEqual(s.library.entries.count, 4)
    let id = try XCTUnwrap(s.library.entries.last?.id)
    XCTAssertTrue(try XCTUnwrap(s.entry(id))["example"].contains("**along the bank**"))
    try s.setNote("phrase note", for: id)
    try s.unmark(in: a.id, mark: mark)
    XCTAssertEqual(s.entry(id)?["note"], "phrase note")
    s.remove(rows[0])
    let reloaded = try LibraryDatabase(folder: folder).load()
    XCTAssertFalse(reloaded.reading[0].cardIDs.contains(rows[0].id))
    XCTAssertEqual(reloaded.entries.first, existing)
    let backup = folder.appending(path: "copy.json")
    try reloaded.save(to: backup)
    XCTAssertEqual(try SheetData.parse(backup).backup?.reading, reloaded.reading)
  }

  @MainActor func testRenamePreservesLocationLinksReviewAndBook() throws {
    let suite = "FolioTests." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let (article, rows) = try sample()
    let store = Store(folder: folder, studyDefaults: defaults)
    SourceLinks.remember(folder, for: "A", defaults: defaults)
    try store.commit(
      Library(entries: rows + [Entry(book: "Other", data: ["word": "stay"])], articles: [article]))
    store.openBook("A")
    store.reveal()
    try store.answer(.good)
    store.browse()
    let original = store.entry(rows[0].id)
    XCTAssertThrowsError(try store.renameBook("A", to: " other "))
    XCTAssertThrowsError(try store.renameBook("A", to: "  "))
    try store.renameBook("A", to: " Stories ")
    let reopened = Store(folder: folder, studyDefaults: defaults)
    XCTAssertEqual(reopened.scope, .book("Stories"))
    XCTAssertEqual(reopened.article(article.id)?.book, "Stories")
    XCTAssertEqual(reopened.article(article.id)?.marks, article.marks)
    XCTAssertEqual(reopened.entry(rows[0].id)?.card, original?.card)
    XCTAssertEqual(reopened.entry(rows[0].id)?["note"], "mine")
    XCTAssertEqual(defaults.dictionary(forKey: SourceLinks.key)?["Stories"] as? String, folder.path)
    XCTAssertNil(defaults.dictionary(forKey: SourceLinks.key)?["A"])
    reopened.start()
    XCTAssertEqual(reopened.current?.id, rows[1].id)
  }

  @MainActor func testNativeSelectionSnapsToWordBoundaries() throws {
    let text = "🍃  It's in the air..."
    let range = try XCTUnwrap(
      ReadingText.wordRange((text as NSString).range(of: "n the a"), in: text))
    XCTAssertEqual((text as NSString).substring(with: range), "in the air")
    XCTAssertNil(ReadingText.wordRange((text as NSString).range(of: "..."), in: text))
  }

  @MainActor func testArticleOnlyBookAndRollback() throws {
    var (a, _) = try sample()
    a.marks = []
    let s = Store(folder: folder)
    try s.addArticles([a])
    XCTAssertEqual(s.books, ["A"])
    let backup = folder.appending(path: "reading.json")
    try s.library.save(to: backup)
    XCTAssertEqual(try SheetData.parse(backup).backup?.reading, [a])
    XCTAssertThrowsError(try s.addArticles([a]))
    let db = try LibraryDatabase(folder: folder)
    a.id = UUID()
    XCTAssertThrowsError(try db.save(a, adding: Entry(book: "A", data: ["word": "new"])))
    XCTAssertTrue(try db.load().entries.isEmpty)
    XCTAssertEqual(try db.load().reading.count, 1)
  }

  @MainActor func testVocabularyToggleAndNotebookKeepSelectionAndProgress() throws {
    let (a, rows) = try sample()
    let s = Store(folder: folder)
    let other = Entry(book: "A", data: ["word": "other"])
    try s.commit(Library(entries: rows + [other], articles: [a]))
    s.selectLibraryScope(.book("A"))
    s.showReader("A")
    XCTAssertEqual(s.reading?.articleID, a.id)
    s.addToNotebook("along the bank")
    XCTAssertEqual(s.library.personalStars("along the bank"), 1)
    s.mark("along the bank", 4)
    s.addToNotebook("ALONG THE BANK")
    XCTAssertEqual(s.library.personalStars("along the bank"), 4)
    XCTAssertEqual(s.library.entries, rows + [other])
    s.showVocabulary(a, selected: rows[1].id)
    XCTAssertNil(s.reading)
    XCTAssertEqual(s.visible, rows)
    XCTAssertEqual(s.current, rows[1])
    s.showReader("A")
    XCTAssertEqual(s.reading?.markID, a.marks.first { $0.entryID == rows[1].id }?.id)
    for index in [0, 1, 1, 0] {
      XCTAssertEqual(s.visible, rows)
      s.showVocabulary(a, selected: rows[index].id)
      XCTAssertEqual(s.current?.id, rows[index].id)
      s.showReader("A")
      XCTAssertEqual(s.reading?.markID, a.marks.first { $0.entryID == rows[index].id }?.id)
    }
    s.selectLibraryScope(.notebook)
    XCTAssertNil(s.reading)
    XCTAssertEqual(s.marked.first?.word, "along the bank")
    s.selectLibraryScope(.book("A"))
    XCTAssertEqual(s.visible, rows + [other])
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().personalStars("along the bank"), 4)
  }

  @MainActor func testNotebookExcerptsSurviveRatingReopenAndEditing() throws {
    let (source, rows) = try sample()
    var a = source
    let mark = a.marks[0]
    let second = a.marks[2]
    let location = (a.text as NSString).paragraphRange(for: mark.range).location
    a.translations = [location: "我们沿岸走着。"]
    let first = a.excerpt(for: mark, entry: rows[0])
    let other = a.excerpt(for: second, entry: rows[0])
    let s = Store(folder: folder)
    try s.commit(Library(entries: rows, articles: [a]))
    s.addToNotebook("walk", excerpt: first)
    try s.setExcerpt("walk", source: first, key: \.meaning, text: "步行")
    try s.setExcerpt("walk", source: first, key: \.note, text: "First")
    s.mark("walk", 4)
    s.addToNotebook("walk", excerpt: other)
    try s.setExcerpt("walk", source: other, key: \.note, text: "Second")
    s.addToNotebook("walk", excerpt: first)
    let copy = Store(folder: folder)
    let item = try XCTUnwrap(copy.library.notebook?["walk"])
    XCTAssertEqual(item.stars, 4)
    XCTAssertEqual(item.excerpts?.count, 2)
    XCTAssertEqual(item.saved(first)?.note, "First")
    XCTAssertEqual(item.saved(first)?.meaning, "步行")
    XCTAssertEqual(item.saved(first)?.translation, "我们沿岸走着。")
    XCTAssertEqual(item.saved(other)?.note, "Second")
    XCTAssertEqual(copy.library.entries, rows)
    let backup = try JSONEncoder().encode(copy.library)
    XCTAssertEqual(try Library.decode(backup).notebook, copy.library.notebook)
    copy.selectLibraryScope(.notebook)
    XCTAssertFalse(copy.canStart)
    try copy.setExcerpt("walk", source: other, key: \.note, text: "edited")
    XCTAssertEqual(copy.library.notebook?["walk"]?.saved(other)?.note, "edited")
    XCTAssertEqual(copy.library.notebook?["walk"]?.saved(first)?.note, "First")
    XCTAssertEqual(copy.library.entries, rows)
    copy.readExcerpt(first)
    XCTAssertEqual(copy.reading?.selection, first.range)
  }

  @MainActor func testExcerptNoteCanRetryAfterWriteFailure() throws {
    let store = Store(folder: folder)
    let excerpt = NotebookExcerpt(note: "original")
    store.addToNotebook("walk", excerpt: excerpt)
    store.selectLibraryScope(.notebook)
    XCTAssertFalse(store.canStart)
    var db: OpaquePointer?
    XCTAssertEqual(sqlite3_open(folder.appending(path: "Library.sqlite").path, &db), SQLITE_OK)
    defer { sqlite3_close(db) }
    let reject = """
      CREATE TRIGGER reject BEFORE INSERT ON ratings
      BEGIN SELECT RAISE(ABORT, 'write failure'); END
      """
    XCTAssertEqual(sqlite3_exec(db, reject, nil, nil, nil), SQLITE_OK)
    XCTAssertThrowsError(try store.setExcerpt("walk", source: excerpt, key: \.note, text: "edited"))
    XCTAssertEqual(store.library.notebook?["walk"]?.saved(excerpt)?.note, "original")
    XCTAssertEqual(sqlite3_exec(db, "DROP TRIGGER reject", nil, nil, nil), SQLITE_OK)
    try store.setExcerpt("walk", source: excerpt, key: \.note, text: "edited")
    let saved = try LibraryDatabase(folder: folder).load().notebook?["walk"]?.saved(excerpt)
    XCTAssertEqual(saved?.note, "edited")
  }

  @MainActor func testLegacyStarCanGainANoteWithoutAnyCard() throws {
    let s = Store(folder: folder)
    s.mark("hello", 3)
    try s.setExcerpt("hello", source: NotebookExcerpt(), key: \.meaning, text: "你好")
    try s.setExcerpt("hello", source: NotebookExcerpt(), key: \.note, text: "Greeting")
    let restored = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(restored.notebook?["hello"]?.excerpts?.count, 1)
    XCTAssertEqual(restored.notebook?["hello"]?.excerpts?.first?.meaning, "你好")
    XCTAssertEqual(restored.notebook?["hello"]?.excerpts?.first?.note, "Greeting")
    XCTAssertTrue(restored.entries.isEmpty)
    s.mark("hello", 0)
    let removal = try XCTUnwrap(s.pendingRemoval)
    guard case .notebook(let saved) = removal else { return XCTFail("Expected notebook removal") }
    XCTAssertEqual(saved.word, "hello")
    XCTAssertFalse(s.canRestart)
    XCTAssertEqual(s.library.personalStars("hello"), 3)
    s.confirm(removal)
    XCTAssertNil(try LibraryDatabase(folder: folder).load().notebook?["hello"])
  }

  func testLocalCollectionWhenSupplied() throws {
    let env = ProcessInfo.processInfo.environment
    let sources: URL
    switch (env["FOLIO_READING_FIXTURE"], env["FOLIO_READING_SOURCES"]) {
    case (let fixture?, let source?):
      try FileManager.default.copyItem(
        at: URL(fileURLWithPath: fixture), to: folder.appending(path: "Library.sqlite"))
      sources = URL(fileURLWithPath: source, isDirectory: true)
    case (nil, nil):
      // Exercise the full link/save/reload path on CI without private reading material.
      sources = folder.appending(path: "Vocabulary", directoryHint: .isDirectory)
      var entries = try SheetData.parse(URL(fileURLWithPath: "Examples/Coast.csv")).build()
      for index in entries.indices { entries[index]["原文路径"] = "../Coast.md" }
      let body = entries.map { $0[.example].replacingOccurrences(of: "**", with: "") }
      try (["# Coast"] + body).joined(separator: "\n\n")
        .write(to: folder.appending(path: "Coast.md"), atomically: true, encoding: .utf8)
      try LibraryDatabase(folder: folder).replace(with: Library(entries: entries))
    default:
      return XCTFail("Supply FOLIO_READING_FIXTURE and FOLIO_READING_SOURCES together")
    }
    let db = try LibraryDatabase(folder: folder)
    let before = try db.load()
    let book = try XCTUnwrap(before.entries.first?.book)
    let articles = try ReadingImport.linked(
      book: book, entries: before.entries, folder: sources, excluding: [])
    try db.addArticles(articles)
    let after = try db.load()
    let ids = Set(articles.flatMap(\.cardIDs))
    let missing = before.entries.filter { $0.book == book && !ids.contains($0.id) }
    print(
      "Reading check: \(articles.count) articles, \(ids.count) linked cards, \(articles.flatMap(\.marks).count) marks, \(articles.flatMap(\.styles).filter { $0.image != nil }.count) images. Missing: \(missing.map(\.word))"
    )
    XCTAssertTrue(missing.isEmpty)
    XCTAssertEqual(after.entries, before.entries)
    XCTAssertEqual(after.notebook, before.notebook)
    XCTAssertEqual(after.reading, articles)
    let cards = Dictionary(uniqueKeysWithValues: after.entries.map { ($0.id, $0) })
    for a in articles {
      for m in a.marks {
        let e = try XCTUnwrap(m.entryID.flatMap { cards[$0] })
        XCTAssertEqual(a.string(m.range), e["example"].components(separatedBy: "**")[1])
      }
    }
    let data = try JSONEncoder().encode(after)
    XCTAssertEqual(try Library.decode(data).reading, articles)
    XCTAssertTrue(
      try ReadingImport.linked(
        book: book, entries: before.entries, folder: sources, excluding: Set(articles.map(\.path))
      ).isEmpty)
  }
}
