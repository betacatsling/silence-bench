import FSRS
import Foundation
import XCTest

@testable import Folio

final class CoreTests: XCTestCase {
  func testImportTemplates() throws {
    for ext in ["md", "csv", "json"] {
      let u = URL(fileURLWithPath: "Examples/词库模板." + ext)
      let rows = try SheetData.parse(u).build()
      XCTAssertEqual(rows.count, 1)
      XCTAssertTrue(rows[0].starred)
      XCTAssertFalse(rows[0]["scene"].isEmpty)
      XCTAssertFalse(rows[0]["example"].isEmpty)
    }
  }
  func testNotebook() throws {
    let old = Data(#"{"entries":[]}"#.utf8)
    var lib = try JSONDecoder().decode(Library.self, from: old)
    let now = Date()
    let fsrs = FSRS(parameters: .init(w: FSRSDefaults.defaultWv6))
    let card = try fsrs.next(card: Card(), now: now, grade: .good).card
    let original = [
      Entry(book: "A", data: ["word": "undergrowth", "star": "1"], card: card),
      Entry(book: "B", data: ["word": "Undergrowth"]),
    ]
    lib.entries = original
    XCTAssertEqual(lib.personalStars("undergrowth"), 0)
    lib.mark("undergrowth", stars: 4)
    XCTAssertEqual(lib.personalStars(original[1].word), 4)
    lib.mark(" UNDERGROWTH ", stars: 5)
    lib.mark("other", stars: 4)
    XCTAssertEqual(lib.notebook?.count, 2)
    XCTAssertEqual(lib.markedWords(stars: 4, query: "").map(\.id), ["other"])
    XCTAssertEqual(lib.markedWords(stars: 0, query: "").map(\.stars), [5, 4])
    XCTAssertEqual(lib.markedWords(stars: 5, query: "GROW").count, 1)
    XCTAssertEqual(lib.entries, original)
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".json")
    defer { try? FileManager.default.removeItem(at: url) }
    try lib.save(to: url)
    let restored = try SheetData.parse(url).backup
    XCTAssertEqual(restored?.notebook, lib.notebook)
    XCTAssertEqual(restored?.entries, original)
    lib.mark("undergrowth", stars: 0)
    XCTAssertEqual(lib.personalStars("undergrowth"), 0)
    XCTAssertEqual(lib.notebook?.count, 1)
    XCTAssertEqual(lib.entries, original)
  }
  func testMDict() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let helper = URL(fileURLWithPath: "Tools/MDict/import_mdict.py")
    let mdx = URL(fileURLWithPath: "Tests/Fixtures/Fixture.mdx")
    let mdd = mdx.deletingPathExtension().appendingPathExtension("mdd")
    let (name, count) = try Reference.importDictionary(mdd, into: dir, helper: helper)
    XCTAssertEqual(count, 6)
    let db = dir.appending(path: name + ".sqlite")
    XCTAssertTrue(Reference.isMDict(db))
    XCTAssertEqual(Reference.article("undergrowth", in: db)?.head, "test")
    XCTAssertTrue(Reference.article("cyclic", in: db) == nil)
    XCTAssertTrue((Reference.resource("icons/logo.png", in: db)?.count ?? 0) > 1000)
    XCTAssertTrue(Reference.resource("main.css", in: db) != nil)
    XCTAssertTrue(Reference.resource("sample.wav", in: db)?.starts(with: "RIFF".utf8) == true)
    XCTAssertThrowsError(try Reference.importDictionary(mdx, into: dir, helper: helper))
    let bad = dir.appending(path: "Bad.mdx")
    try Data([0, 0, 0, 3, 1, 2, 3]).write(to: bad)
    XCTAssertThrowsError(try Reference.importDictionary(bad, into: dir, helper: helper))
    XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appending(path: "Bad.sqlite").path))
  }
  func testReferences() throws {
    let url = URL(fileURLWithPath: "Resources/WordNet.sqlite")
    let senses = Reference.lookup("Creep", in: url)
    XCTAssertEqual(senses.count, 8)
    XCTAssertTrue(senses.contains { $0.contains("creep") || $0.contains("slowly") })
    XCTAssertTrue(!Reference.lookup("pick off", in: url).isEmpty)
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let sample = URL(fileURLWithPath: "Examples/独立词典.tsv")
    let (name, count) = try Reference.importTSV(sample, into: dir)
    XCTAssertEqual(count, 3)
    let file = dir.appending(path: name + ".sqlite")
    XCTAssertEqual(Reference.lookup("forge", in: file).count, 2)
    XCTAssertTrue(Reference.lookup("forge", in: file)[0].contains("\n"))
    XCTAssertThrowsError(try Reference.importTSV(sample, into: dir))
    XCTAssertThrowsError(
      try Reference.importTSV(URL(fileURLWithPath: "Examples/词库模板.csv"), into: dir))
    XCTAssertEqual(Reference.components("impervious to"), ["impervious"])
  }
  func testRoundTrip() throws {
    let card = Entry(
      book: "Test", data: ["word": "ice", "自定义": "山洞", "example": "\"nice,\n ice\""])
    var s = SheetData([], name: "Test")
    s.raw = try SheetData.csv(SheetData.export([card]), ",")
    s.configure(true)
    XCTAssertEqual(try s.build().first?.data, card.data)
    XCTAssertThrowsError(try SheetData.csv("a,\"hi", ","))
  }
  func testScheduleAndMerge() throws {
    let fsrs = FSRS(parameters: .init(w: FSRSDefaults.defaultWv6))
    let now = Date()
    var card = Entry(book: "Test", data: ["word": "ice"])
    let incoming = [card, card]
    card.card = try fsrs.next(card: Card(), now: now, grade: .good).card
    var library = Library(entries: [card])
    library.merge(incoming, update: false)
    library.merge(incoming, update: true)
    XCTAssertEqual(library.entries.count, 2)
    XCTAssertEqual(library.entries.first, card)
    XCTAssertFalse(card.due(now))
    XCTAssertTrue(card.due(now.addingTimeInterval(864000)))
    let u = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: u) }
    try library.save(to: u)
    XCTAssertEqual(try Library.read(u).entries, library.entries)
  }
}
