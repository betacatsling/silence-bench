import FSRS
import Foundation
import XCTest

@testable import Folio

final class BookImportTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  func testStableFieldsAndCustomColumnsRoundTrip() throws {
    let keys = [
      "word", "meaning", "example", "translation", "scene", "note", "group", "ipa", "pos",
      "definition", "source", "tags", "star",
    ]
    XCTAssertEqual(EntryField.keys, keys)
    var entry = Entry(book: "River", data: ["原文路径": "../one.md", "notes": "custom"])
    for field in EntryField.allCases {
      XCTAssertEqual(EntryField.matching(field.labels.chinese), field)
      entry[field] = "test-\(field.rawValue)"
      XCTAssertEqual(entry.data[field.rawValue], entry[field])
    }
    XCTAssertEqual(Set(entry.extra), ["原文路径", "notes"])
    var sheet = SheetData([], name: entry.book)
    sheet.raw = try SheetData.csv(SheetData.export([entry]), ",")
    sheet.configure(true)
    XCTAssertEqual(try sheet.build().first?.data, entry.data)
    let backup = try JSONEncoder().encode(Library(entries: [entry]))
    XCTAssertEqual(try Library.decode(backup).entries, [entry])
  }

  func testColumnMappingCanKeepIgnoreOrRemapHeaders() throws {
    var sheet = SheetData([], name: "River")
    sheet.raw = [["Term", "翻译", "back", "自定"], ["bank", "河岸", "备用", "甲"]]
    sheet.configure(true)
    XCTAssertThrowsError(try sheet.build())
    sheet.mapping[2] = .ignore
    XCTAssertEqual(try sheet.build().first?.data, ["word": "bank", "meaning": "河岸", "自定": "甲"])
    sheet.mapping[2] = .original
    XCTAssertEqual(try sheet.build().first?["back"], "备用")
    sheet.mapping[2] = .field(.note)
    XCTAssertEqual(try sheet.build().first?[.note], "备用")
    sheet.configure(false)
    XCTAssertEqual(try sheet.build().last?[.example], "备用")
  }

  @MainActor func testPreviewConsumesEachExistingSenseOnceAndPreservesProgress() throws {
    let store = Store(folder: folder)
    let original = Entry(
      book: "A", data: ["word": "bank", "meaning": "河岸", "note": "mine"],
      card: Card())
    try store.commit(Library(entries: [original]))
    let sheet = SheetData(
      [
        ["word": "BANK", "meaning": "river"], ["word": "bank", "meaning": "finance"],
        ["word": "  "],
      ], name: "A")
    let plan = try BookImport(sheet, in: store.library)
    XCTAssertEqual(plan.valid, 2)
    XCTAssertEqual(plan.matched, 1)
    XCTAssertEqual(plan.skipped, 1)
    try store.importBook(plan, update: false, fill: false)
    XCTAssertEqual(store.library.entries.count, 1 + plan.valid - plan.matched)
    XCTAssertEqual(store.library.entries.first, original)
    XCTAssertEqual(store.library.entries.last?[.meaning], "finance")
    let ids = store.library.entries.map(\.id)

    let reimport = try BookImport(sheet, in: store.library)
    XCTAssertEqual(reimport.matched, 2)
    try store.importBook(reimport, update: true, fill: false)
    let entries = try LibraryDatabase(folder: folder).load().entries
    XCTAssertEqual(entries.map(\.id), ids)
    XCTAssertEqual(entries.map { $0[.meaning] }, ["river", "finance"])
    XCTAssertEqual(entries.first?.card, original.card)
    XCTAssertEqual(entries.first?[.note], "mine")
  }

  @MainActor func testRestoreKeepsRecoverableBackupAndAcceptsNotebookOnly() throws {
    let store = Store(folder: folder)
    let original = Entry(book: "A", data: ["word": "bank"])
    try store.commit(Library(entries: [original]))
    var sheet = SheetData([], name: "Copy")
    var backup = Library()
    sheet.backup = backup
    XCTAssertThrowsError(try BookImport(sheet, in: store.library))
    backup.mark("ocean", stars: 4)
    sheet.backup = backup
    let plan = try BookImport(sheet, in: store.library)
    try store.importBook(plan, update: false, fill: false)
    let files = try FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil)
    let copy = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("BeforeRestore-") })
    XCTAssertEqual(try Library.read(copy).entries, [original])
    let restored = try LibraryDatabase(folder: folder).load()
    XCTAssertTrue(restored.entries.isEmpty)
    XCTAssertEqual(restored.notebook, backup.notebook)
    XCTAssertFalse(store.studying)
  }

  @MainActor func testBuiltInBooksHaveStableNamesAndOpenWithoutReimport() throws {
    let catalog = BuiltInBook.catalog(from: [
      ["word": "first", "tags": "cet4 cet6"], ["word": "second", "tags": "cet40"],
    ])
    XCTAssertEqual(Set(catalog.map(\.name)).count, catalog.count)
    let book = try XCTUnwrap(catalog.first { $0.name == "大学英语四级" })
    XCTAssertEqual(book.rows.count, 1)
    let store = Store(folder: folder)
    try store.openBuiltInBook(book)
    let original = store.library.entries
    XCTAssertEqual(original.map(\.word), ["first"])
    try store.openBuiltInBook(book)
    XCTAssertEqual(store.library.entries, original)
  }
}
