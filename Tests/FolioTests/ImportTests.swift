import Foundation
import XCTest

@testable import Folio

final class ImportTests: XCTestCase {
  func testSampleBook() throws {
    let sheet = try SheetData.parse(URL(fileURLWithPath: "Examples/Coast.csv"))
    let words = try sheet.build()
    XCTAssertEqual(words.count, 12)
    XCTAssertEqual(words.filter(\.starred).count, 3)
    XCTAssertEqual(words.first?["scene"], "灯塔小径")
  }
  func testInvalidBackupCannotBecomeWordList() throws {
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: file) }
    let entry = Entry(book: "Test", data: ["word": "sunset"])
    try Library(entries: [entry, entry]).save(to: file)
    XCTAssertThrowsError(try SheetData.parse(file))
  }
  func testChapterCollectionAndRelativeLink() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = root.appending(path: "Book", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func save(_ text: String, _ path: String) throws {
      try text.write(to: folder.appending(path: path), atomically: true, encoding: .utf8)
    }
    try save("# Seaside", "README.md")
    try save(
      "# One\n## tide\n/taɪd/　*n.*　**潮汐**\n> low **tide**\n> 退潮\n[Notes](../Original.md) › Beach",
      "01-tide.md")
    try save("## Not a card", "AZ.md")
    try save("Original", "../Original.md")
    let sheet = try SheetData.parse(folder)
    XCTAssertEqual(sheet.name, "Seaside")
    let entries = try sheet.build()
    XCTAssertEqual(entries.count, 1)
    let e = try XCTUnwrap(entries.first)
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    SourceLinks.remember(folder, for: e.book, defaults: defaults)
    XCTAssertEqual(
      SourceLinks.resolve(e["原文路径"], book: e.book, defaults: defaults)?.lastPathComponent,
      "Original.md")
    XCTAssertNil(SourceLinks.resolve("../../outside.md", book: e.book, defaults: defaults))
  }
}
