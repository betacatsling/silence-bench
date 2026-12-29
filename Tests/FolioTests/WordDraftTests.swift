import Foundation
import XCTest

@testable import Folio

final class WordDraftTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  @MainActor
  func testNewWordParksAtTopWithoutInsertingBlankCards() throws {
    let store = Store(folder: folder)
    store.mark("river", 4)
    store.selectLibraryScope(.notebook)
    store.new()
    XCTAssertNil(store.panel)
    XCTAssertNil(store.selectedWord)
    XCTAssertNil(store.notebookSelection)
    XCTAssertFalse(store.canRestart)
    let draft = try XCTUnwrap(store.activeWordDraft)
    XCTAssertFalse(draft.canSave)
    XCTAssertThrowsError(try store.saveWordDraft(draft))
    draft.entry[.word] = "bank"
    draft.entry[.note] = "in progress"
    store.notebookSelection = "river"
    XCTAssertNil(store.activeWordDraft)
    XCTAssertEqual(store.selectedWord, "river")
    store.new()
    XCTAssertTrue(store.activeWordDraft === draft)
    XCTAssertEqual(draft.entry[.note], "in progress")
    store.dismissWordDraft(draft)
    XCTAssertEqual(store.selectedWord, "river")
    XCTAssertNil(store.newWordDraft)
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertTrue(saved.entries.isEmpty)
    XCTAssertEqual(saved.notebook?.count, 1)
  }

  @MainActor
  func testNewWordInheritsBookAndChapterAndSurvivesReload() throws {
    let store = Store(folder: folder)
    try store.put(Entry(book: "Sea", data: ["word": "bay", "group": "A"]))
    store.selectLibraryScope(.group("Sea", "A"))
    store.new("  lantern ")
    let draft = try XCTUnwrap(store.activeWordDraft)
    XCTAssertEqual(store.scope, .notebook)
    XCTAssertEqual(draft.entry.book, "Sea")
    XCTAssertEqual(draft.entry[.group], "A")
    draft.entry[.meaning] = "提灯"
    draft.entry[.note] = "第一行\n第二行"
    draft.fields.append(.init(name: "搭配", value: "carry a lantern"))
    store.query = "nothing"
    store.notebookFilter = 5
    try store.saveWordDraft(draft)
    XCTAssertNil(store.activeWordDraft)
    XCTAssertEqual(store.selectedWord, "lantern")
    XCTAssertEqual(store.notebookFilter, 0)
    XCTAssertEqual(store.query, "")
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.count, 2)
    let card = try XCTUnwrap(saved.entries.last)
    XCTAssertEqual(card.word, "lantern")
    XCTAssertEqual(card["搭配"], "carry a lantern")
    XCTAssertEqual(saved.personalStars("lantern"), 1)
    let source = try XCTUnwrap(saved.notebook?["lantern"]?.saved(.from(card)))
    XCTAssertEqual(source.meaning, "提灯")
    XCTAssertEqual(source.note, "第一行\n第二行")
  }

  @MainActor
  func testEditingOneSensePreservesIndependentNotesAndExistingRatings() throws {
    let store = Store(folder: folder)
    let other = NotebookExcerpt(example: "the river bank", note: "unrelated")
    store.mark("bank", 5, excerpt: other)
    store.new("bank")
    let draft = try XCTUnwrap(store.activeWordDraft)
    draft.entry[.note] = "book note"
    draft.entry[.meaning] = "noun"
    try store.saveWordDraft(draft)
    XCTAssertEqual(store.library.personalStars("bank"), 5)
    let entry = try XCTUnwrap(store.current ?? store.library.entries.first)
    let source = try XCTUnwrap(store.library.notebook?["bank"]?.saved(.from(entry)))
    try store.setExcerpt("bank", source: source, key: \.note, text: "personal")
    store.editWord(entry)
    let edit = try XCTUnwrap(store.activeWordDraft)
    XCTAssertEqual(edit.entry[.note], "personal")
    edit.entry[.note] = "revised personal"
    edit.entry[.word] = "banking"
    edit.entry[.example] = "Online banking"
    store.mark("banking", 3)
    try store.saveWordDraft(edit)
    XCTAssertEqual(store.selectedWord, "banking")
    let saved = try LibraryDatabase(folder: folder).load()
    XCTAssertEqual(saved.entries.first?[.note], "book note")
    XCTAssertEqual(saved.notebook?["bank"]?.excerpts, [other])
    XCTAssertEqual(saved.personalStars("bank"), 5)
    XCTAssertEqual(saved.personalStars("banking"), 3)
    let moved = try XCTUnwrap(saved.notebook?["banking"]?.excerpts?.first)
    XCTAssertEqual(moved.id, source.id)
    XCTAssertEqual(moved.note, "revised personal")
    XCTAssertEqual(moved.example, "Online banking")
  }

  @MainActor
  func testCustomFieldsAndDelayedEditsKeepScheduleAndInternalMetadata() throws {
    let store = Store(folder: folder)
    let card = Entry(
      book: "Test",
      data: [
        "word": "bay", "习语": "at bay",
        Entry.sourcePathKey: "Book.md",
      ])
    try store.put(card)
    store.editWord(card, focusing: "习语")
    let draft = try XCTUnwrap(store.activeWordDraft)
    XCTAssertEqual(draft.initialField, "习语")
    XCTAssertEqual(draft.fields.count, 1)
    for invalid in ["", "note", "笔记", Entry.sourcePathKey, " 习语 "] {
      draft.fields.append(.init(name: invalid, value: "x"))
      XCTAssertFalse(draft.canSave)
      draft.fields.removeLast()
    }
    draft.fields[0].name = "搭配"
    draft.fields[0].value = "keep at bay"
    draft.entry.book = "Other"
    let reviewed = try StudyPlan.review(card, grade: .good, at: Date())
    try store.put(reviewed)
    try store.setNote("later note", for: card.id)
    try store.saveWordDraft(draft)
    let saved = try XCTUnwrap(store.entry(card.id))
    XCTAssertEqual(saved.card, reviewed.card)
    XCTAssertEqual(saved[.note], "later note")
    XCTAssertEqual(saved[Entry.sourcePathKey], "Book.md")
    XCTAssertEqual(saved.book, "Other")
    XCTAssertEqual(saved.customKeys, ["搭配"])
    XCTAssertEqual(saved["搭配"], "keep at bay")
    XCTAssertEqual(store.library.personalStars("bay"), 0)
    store.editWord(saved)
    let second = try XCTUnwrap(store.activeWordDraft)
    second.fields.removeAll()
    try store.saveWordDraft(second)
    XCTAssertEqual(store.entry(card.id)?.customKeys, [])
  }

  @MainActor
  func testNotebookFailureRollsBackCardAndKeepsDraft() throws {
    let store = Store(folder: folder)
    store.new("lamp")
    let draft = try XCTUnwrap(store.activeWordDraft)
    let invalid = NotebookWord(word: "lamp", stars: 9)
    XCTAssertThrowsError(try store.put(draft.entry, notebookChanges: [invalid]))
    XCTAssertTrue(store.activeWordDraft === draft)
    XCTAssertNil(store.entry(draft.entry.id))
    XCTAssertTrue(try LibraryDatabase(folder: folder).load().isEmpty)
    try store.saveWordDraft(draft)
    XCTAssertEqual(store.library.entries.count, 1)
  }
}
