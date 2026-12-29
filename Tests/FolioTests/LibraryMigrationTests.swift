import FSRS
import Foundation
import SQLite3
import XCTest

@testable import Folio

final class LibraryMigrationTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let cardID = "376346AA-0754-4B0C-AE95-4C9C55FF86D6"

  override func setUpWithError() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // Freeze the original schema and wire format independently of today's Codable models.
    try execute(
      """
      CREATE TABLE entries(id TEXT PRIMARY KEY NOT NULL, content BLOB NOT NULL);
      CREATE TABLE ratings(term TEXT PRIMARY KEY NOT NULL, content BLOB NOT NULL);
      INSERT INTO entries VALUES ('\(cardID)', CAST('{
        "id":"\(cardID)","book":"Coast","data":{"word":"Bank","star":"1","自定义":"河岸"},
        "card":{"due":800000000,"state":2,"reps":8,"lapses":1,"lastReview":799913600,
          "stability":3.5,"difficulty":4.25,"elapsedDays":1,"scheduledDays":1,"learningSteps":0}
      }' AS BLOB));
      INSERT INTO ratings VALUES ('bank', CAST('{"word":"Bank","stars":4}' AS BLOB));
      PRAGMA user_version=1;
      """)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder)
  }

  func testUpgradeKeepsCardsAndRatingsAndAllowsLinkedReading() throws {
    let database = try LibraryDatabase(folder: folder)
    XCTAssertEqual(try schemaVersion(), 2)
    let migrated = try database.load()
    let entry = try XCTUnwrap(migrated.entries.first)
    XCTAssertEqual(entry.id.uuidString, cardID)
    XCTAssertEqual(entry.book, "Coast")
    XCTAssertEqual(entry.data, ["word": "Bank", "自定义": "河岸"])
    XCTAssertEqual(
      entry.card,
      Card(
        due: Date(timeIntervalSinceReferenceDate: 800_000_000), stability: 3.5, difficulty: 4.25,
        elapsedDays: 1, scheduledDays: 1, reps: 8, lapses: 1, state: .review,
        lastReview: Date(timeIntervalSinceReferenceDate: 799_913_600)))
    XCTAssertEqual(migrated.personalStars("bank"), 4)
    XCTAssertEqual(migrated.notebook?["bank"]?.excerpts?.map(\.entryID), [entry.id])
    XCTAssertTrue(migrated.reading.isEmpty)

    let mark = ReadingMark(
      range: NSRange(location: 0, length: 4), entryID: entry.id, word: entry.word)
    let article = ReadingArticle(
      book: entry.book, title: "River", source: "", path: "", text: entry.word, styles: [],
      marks: [mark])
    try database.addArticles([article])
    let reopened = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(reopened.entries, migrated.entries)
    XCTAssertEqual(reopened.notebook, migrated.notebook)
    XCTAssertEqual(reopened.reading, [article])
  }

  func testFailedUpgradeKeepsVersionAndCanRetry() throws {
    try execute("CREATE TABLE articles(placeholder TEXT)")
    XCTAssertThrowsError(try LibraryDatabase(folder: folder))
    XCTAssertEqual(try schemaVersion(), 1)
    try execute("DROP TABLE articles")
    let library = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(try schemaVersion(), 2)
    XCTAssertEqual(library.entries.first?.id.uuidString, cardID)
    XCTAssertEqual(library.personalStars("bank"), 4)
  }

  func testFailedReplacementRollsBackAllThreeTables() throws {
    let database = try LibraryDatabase(folder: folder)
    let article = ReadingArticle(
      book: "Coast", title: "River", source: "", path: "", text: "Bank", styles: [])
    try database.addArticles([article])
    let before = try database.load()
    // Fail the final insert, after the original entries and articles have been deleted.
    try execute(
      """
      CREATE TRIGGER reject_rating BEFORE INSERT ON ratings
      BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END;
      """)
    var replacement = Library(entries: [Entry(book: "Other", data: ["word": "sea"])])
    replacement.mark("sea", stars: 2)
    XCTAssertThrowsError(try database.replace(with: replacement))
    let reopened = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(reopened.entries, before.entries)
    XCTAssertEqual(reopened.notebook, before.notebook)
    XCTAssertEqual(reopened.reading, before.reading)
    try execute("DROP TRIGGER reject_rating")
    try database.replace(with: replacement)
    XCTAssertEqual(try database.load().entries, replacement.entries)
  }

  func testBookmarkFailureRollsBackThenRemovalSurvivesReopen() throws {
    let database = try LibraryDatabase(folder: folder)
    try execute("""
      CREATE TRIGGER reject_notebook BEFORE INSERT ON ratings
      BEGIN SELECT RAISE(ABORT, 'simulated migration failure'); END;
      """)
    XCTAssertThrowsError(try database.load())
    try execute("DROP TRIGGER reject_notebook")
    let retried = try database.load()
    XCTAssertEqual(retried.personalStars("bank"), 4)
    XCTAssertEqual(retried.notebook?["bank"]?.excerpts?.count, 1)
    XCTAssertFalse(try XCTUnwrap(retried.entries.first).starred)
    try database.setRating("bank", stars: 0)
    XCTAssertNil(try LibraryDatabase(folder: folder).load().notebook?["bank"])
  }

  func testRestoreMergesAllLocationsWithoutChangingExistingNotes() throws {
    let linked = Entry(book: "A", data: ["word": " bank ", "star": "yes", "note": "card"])
    let other = Entry(book: "B", data: ["word": "BANK", "star": "★", "note": "other"])
    let fresh = Entry(book: "C", data: ["word": "Sea", "star": "1", "meaning": "海"])
    let skipped = Entry(book: "D", data: ["word": "wind", "star": "0"])
    let marks = [0, 5].map {
      ReadingMark(range: NSRange(location: $0, length: 4), entryID: linked.id, word: "bank")
    }
    let article = ReadingArticle(
      book: "A", title: "River", source: "", path: "", text: "bank bank", styles: [], marks: marks)
    var first = article.excerpt(for: marks[0], entry: linked)
    first.meaning = "my meaning"
    first.note = "my note"
    let personal = NotebookExcerpt(note: "unlinked note")
    let existing = NotebookWord(word: "Bank", stars: 5, excerpts: [personal, first])
    let backup = Library(
      notebook: ["bank": existing], entries: [linked, other, fresh, skipped], articles: [article])
    let repository = LibraryRepository(folder: folder)
    try repository.replace(with: Library.decode(JSONEncoder().encode(backup)))
    let result = repository.library
    XCTAssertEqual(result.notebook?.count, 2)
    let item = try XCTUnwrap(result.notebook?["bank"])
    XCTAssertEqual(item.stars, 5)
    XCTAssertEqual(item.word, "Bank")
    let excerpts = try XCTUnwrap(item.excerpts)
    XCTAssertEqual(Array(excerpts.prefix(2)), [personal, first])
    XCTAssertEqual(excerpts.map(\.note), ["unlinked note", "my note", "card", "other"])
    XCTAssertEqual(excerpts.last?.entryID, other.id)
    XCTAssertEqual(item.saved(article.excerpt(for: marks[1], entry: linked))?.note, "card")
    XCTAssertEqual(result.personalStars("sea"), 1)
    XCTAssertEqual(result.notebook?["sea"]?.excerpts?.first?.meaning, "海")
    XCTAssertFalse(result.entries.contains(where: \.starred))
    XCTAssertEqual(result.entries.first?[.note], "card")
    let reopened = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(reopened.notebook, result.notebook)
    XCTAssertEqual(reopened.entries, result.entries)
    XCTAssertEqual(reopened.reading, [article])
  }

  @MainActor func testImportAndShortcutDoNotResetRatingsOrDuplicatePassages() throws {
    let store = Store(folder: folder)
    store.mark("shore", 5)
    let sheet = SheetData([["word": "Shore", "星标": "是", "note": "original"]], name: "Coast")
    let plan = try BookImport(sheet, in: store.library)
    try store.importBook(plan, update: true, fill: false)
    let item = try XCTUnwrap(store.library.notebook?["shore"])
    XCTAssertEqual(item.stars, 5)
    XCTAssertEqual(item.excerpts?.first?.note, "original")
    XCTAssertFalse(store.canPerformWordAction(.addToNotebook))
    store.performWordAction(.addToNotebook)
    try store.importBook(plan, update: true, fill: false)
    XCTAssertEqual(store.library.notebook?["shore"], item)
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().notebook?["shore"], item)
  }

  private func withConnection<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    guard sqlite3_open(folder.appending(path: "Library.sqlite").path, &db) == SQLITE_OK, let db
    else {
      throw Problem("Cannot open test database")
    }
    return try body(db)
  }

  private func execute(_ sql: String) throws {
    try withConnection { db in
      guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
        throw Problem(String(cString: sqlite3_errmsg(db)))
      }
    }
  }

  private func schemaVersion() throws -> Int32 {
    try withConnection { db in
      var statement: OpaquePointer?
      defer { sqlite3_finalize(statement) }
      guard sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &statement, nil) == SQLITE_OK,
        sqlite3_step(statement) == SQLITE_ROW
      else { throw Problem(String(cString: sqlite3_errmsg(db))) }
      return sqlite3_column_int(statement, 0)
    }
  }
}
