import FSRS
import Foundation
import XCTest

@testable import Folio

final class LibraryTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  override func setUpWithError() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder)
  }
  private func entry(_ word: String, due: TimeInterval? = nil) -> Entry {
    Entry(
      book: "Test", data: ["word": word, "group": "Lesson", "meaning": "词义"],
      card: due.map { Card(due: now.addingTimeInterval($0)) })
  }

  func testMigrationAndSubsequentUpdates() throws {
    var old = Library(entries: [entry("lake"), entry("river", due: 60)])
    old.mark("lake", stars: 4)
    let file = folder.appending(path: "Library.json")
    try old.save(to: file)
    let snapshot = try Data(contentsOf: file)
    var new = old.entries[0]
    do {
      let database = try LibraryDatabase(folder: folder)
      XCTAssertEqual(try database.load().entries, old.entries)
      XCTAssertEqual(try database.load().notebook, old.notebook)
      new = try StudyPlan.review(new, grade: .good, at: now)
      try database.update(new)
      try database.setRating("LAKE", stars: 2)
    }
    let reopened = try LibraryDatabase(folder: folder)
    let lib = try reopened.load()
    XCTAssertEqual(lib.entries, [new, old.entries[1]])
    XCTAssertEqual(lib.personalStars("lake"), 2)
    XCTAssertEqual(try Data(contentsOf: file), snapshot)
    try reopened.setRating("lake", stars: 0)
    XCTAssertEqual(try reopened.load().personalStars("lake"), 0)
    try reopened.replace(with: Library())
    XCTAssertTrue(try LibraryDatabase(folder: folder).load().entries.isEmpty)
  }
  func testFailedMigrationCanRetry() throws {
    let url = folder.appending(path: "Library.json")
    try Data("broken".utf8).write(to: url)
    XCTAssertThrowsError(try LibraryDatabase(folder: folder))
    let valid = Library(entries: [entry("lake")])
    try valid.save(to: url)
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().entries, valid.entries)
  }
  func testDuplicateIDRollsBackBothTables() throws {
    let db = try LibraryDatabase(folder: folder)
    var lib = Library(entries: [entry("lake")])
    lib.mark("lake", stars: 3)
    try db.replace(with: lib)
    let duplicate = entry("invalid")
    XCTAssertThrowsError(try db.replace(with: Library(entries: [duplicate, duplicate])))
    XCTAssertThrowsError(try db.update(duplicate))
    XCTAssertEqual(try db.load().entries, lib.entries)
    XCTAssertEqual(try db.load().notebook, lib.notebook)
  }
  func testDueOrderIsStableWithFreshWordsInterleaved() throws {
    let rows = [
      entry("fresh"), entry("later", due: 1), entry("now", due: 0), entry("old", due: -9),
      entry("tie", due: -9),
    ]
    var stream = try XCTUnwrap(StudyStream(entries: rows, now: now))
    for expected in [3, 0, 4, 2] {
      XCTAssertEqual(stream.cursor, expected)
      let updated = try StudyPlan.review(rows[expected], grade: .good, at: now)
      stream.advance(after: updated, missed: false, now: now)
    }
  }
  func testIndexTracksScheduleAndSearchChanges() {
    var entries = [entry("River", due: -1), entry("delta", due: 2), entry("sea", due: 2)]
    var index = LibraryIndex(entries: entries, now: now)
    let old = entries[0]
    entries[0][.word] = "Riverside"
    entries[0].card = Card(due: now.addingTimeInterval(5))
    index.update(at: 0, from: old, to: entries[0], now: now)
    XCTAssertEqual(index.totals[.due], 0)
    XCTAssertEqual(index.nextDue, now.addingTimeInterval(2))
    XCTAssertEqual(index.matching(entries, scope: .all, query: "RIVERSIDE", now: now), [entries[0]])
    XCTAssertEqual(
      index.matching(entries, scope: .group("Test", "Lesson"), query: "词义", now: now), entries)
    XCTAssertTrue(index.matching(entries, scope: .notebook, query: "", now: now).isEmpty)
    index.advance(to: now.addingTimeInterval(2))
    XCTAssertEqual(index.totals[.due], 2)
    index.advance(to: now.addingTimeInterval(6))
    XCTAssertEqual(index.totals[.due], 3)
    XCTAssertNil(index.nextDue)
    index.advance(to: now)
    XCTAssertEqual(index.totals[.due], 0)
  }
  func testTwoReviewChoices() throws {
    let e = entry("fresh")
    let first = try StudyPlan.review(e, grade: .again, at: now)
    let second = try StudyPlan.review(e, grade: .good, at: now)
    XCTAssertEqual(first.card?.due, now.addingTimeInterval(60))
    XCTAssertEqual(second.card?.due, now.addingTimeInterval(600))
  }
}
