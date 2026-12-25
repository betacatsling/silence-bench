import Foundation
import XCTest

@testable import Folio

final class ReadingWorkflowTests: XCTestCase {
  private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
  private let bank = Entry(book: "A", data: ["word": "bank", "group": "I"])
  private let river = Entry(book: "A", data: ["word": "river", "group": "II"])
  private var story: ReadingArticle {
    ReadingArticle(
      book: "A", title: "Shore", source: "", path: "", text: "bank river bank tide", styles: [],
      marks: [
        ReadingMark(range: NSRange(location: 0, length: 4), entryID: bank.id, word: "bank"),
        ReadingMark(range: NSRange(location: 5, length: 5), entryID: river.id, word: "river"),
        ReadingMark(range: NSRange(location: 11, length: 4), entryID: bank.id, word: "bank"),
      ])
  }

  override func tearDownWithError() throws {
    if FileManager.default.fileExists(atPath: folder.path) {
      try FileManager.default.removeItem(at: folder)
    }
  }

  @MainActor func testRepeatedOccurrenceSurvivesTabSwitchAndNewSelectionWins() throws {
    let store = Store(folder: folder)
    let article = story
    try store.commit(Library(entries: [bank, river], articles: [article]))
    store.openReading(try XCTUnwrap(store.origins(bank).last))
    for _ in 0..<3 {
      store.showVocabulary(article, selected: bank.id)
      store.showReader("A")
      XCTAssertEqual(store.reading?.markID, article.marks.last?.id)
    }
    store.showVocabulary(article, selected: bank.id)
    store.selection = river.id
    store.showReader("A")
    XCTAssertEqual(store.reading?.markID, article.marks[1].id)
  }

  @MainActor func testExcerptAtSharedRangeUsesTheSavedSense() throws {
    let store = Store(folder: folder)
    var article = story
    let sense = Entry(book: "A", data: ["word": "bank", "meaning": "a financial institution"])
    let mark = ReadingMark(range: article.marks[0].range, entryID: sense.id, word: "bank")
    article.marks.append(mark)
    try store.commit(Library(entries: [bank, river, sense], articles: [article]))
    store.readExcerpt(article.excerpt(for: mark, entry: sense))
    XCTAssertEqual(store.reading?.markID, mark.id)
  }

  @MainActor func testStaleSelectionCannotPointOutsideVisibleResults() throws {
    let store = Store(folder: folder)
    try store.commit(Library(entries: [bank, river]))
    store.query = "river"
    store.selection = bank.id
    XCTAssertEqual(store.current?.id, river.id)
    store.mark("bank", 2)
    store.mark("river", 4)
    store.selectLibraryScope(.notebook)
    store.notebookFilter = 4
    store.notebookSelection = "bank"
    XCTAssertEqual(store.selectedWord, "river")
  }

  @MainActor func testArticleUpdateKeepsOtherOriginsOrderedAndRollsBackFailure() throws {
    let store = Store(folder: folder)
    let articles = [story, story, story]
    let middle = articles[1]
    try store.commit(Library(entries: [bank, river], articles: articles))
    try store.unmark(in: middle.id, mark: middle.marks[0])
    let after = try XCTUnwrap(store.article(middle.id))
    XCTAssertEqual(
      store.origins(bank).map(\.articleID),
      [articles[0].id, articles[0].id, middle.id, articles[2].id, articles[2].id])
    let origins = store.origins(bank)
    XCTAssertThrowsError(try store.repository.save(after, adding: bank))
    var invalid = after
    invalid.marks[0].entryID = UUID()
    XCTAssertThrowsError(try store.repository.save(invalid, adding: nil))
    XCTAssertEqual(store.origins(bank), origins)
    XCTAssertEqual(store.library.entries, [bank, river])
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().reading, store.library.reading)
  }

  @MainActor func testAmbiguousSpellingAndEditingWordDoNotReuseWrongCard() throws {
    let store = Store(folder: folder)
    var other = Entry(book: "A", data: ["word": "TIDE"])
    let foreign = Entry(book: "B", data: ["word": "tide"])
    let article = story
    try store.commit(Library(entries: [bank, river, other, foreign], articles: [article]))
    let tide = ReadingMark(range: NSRange(location: 16, length: 4), word: "tide")
    try store.highlight(in: article.id, mark: tide)
    XCTAssertEqual(store.origins(other).first?.markID, tide.id)
    try store.unmark(in: article.id, mark: tide)
    other[.word] = "sea"
    try store.put(other)
    try store.highlight(in: article.id, mark: tide)
    XCTAssertTrue(store.origins(other).isEmpty)
    let added = try XCTUnwrap(store.library.entries.last)
    XCTAssertEqual(added.book, "A")
    XCTAssertEqual(store.groups["A"], ["I", "II", "Shore"])
    XCTAssertEqual(store.repository.matching(.group("A", "Shore"), query: "TIDE"), [added])
    try store.unmark(in: article.id, mark: tide)
    other[.word] = "tide"
    try store.put(other)
    try store.highlight(in: article.id, mark: tide)
    XCTAssertTrue(store.origins(other).isEmpty)
    XCTAssertTrue(store.origins(added).isEmpty)
    XCTAssertEqual(store.library.entries.count, 6)
    XCTAssertEqual(try LibraryDatabase(folder: folder).load().entries, store.library.entries)
  }
}

extension ReadingWorkflowTests {
  @MainActor func testStudyAndNotebookUseTheArticleAndSentenceChosenByTheReader() throws {
    let store = Store(folder: folder)
    let article = story
    try store.commit(Library(entries: [bank, river], articles: [story, article]))
    let chosen = try XCTUnwrap(store.origins(bank).last)
    store.openReading(chosen)
    store.showVocabulary(article, selected: bank.id)
    XCTAssertEqual(store.notebookSource(bank).articleID, article.id)
    XCTAssertEqual(store.notebookSource(bank).range, article.marks.last?.range)
    store.start()
    XCTAssertEqual(store.preferredOrigin(bank), chosen)
    XCTAssertEqual(store.preferredOrigin(river)?.articleID, article.id)
    store.browse()
    store.clearArticleFilter()
    XCTAssertEqual(store.preferredOrigin(bank), store.origins(bank).first)
  }

  @MainActor func testRemovingLastChapterEntryKeepsArticleFilterAndReadingTabs() throws {
    let store = Store(folder: folder)
    let article = story
    let unrelated = Entry(book: "B", data: ["word": "sea"])
    try store.commit(Library(entries: [bank, river, unrelated]))
    store.selectLibraryScope(.book("A"))
    XCTAssertFalse(store.hasReadingSource)
    try store.addArticles([article])
    XCTAssertTrue(store.hasReadingSource)
    store.chooseReadingArticle(article)
    store.showVocabulary(article, selected: bank.id)
    XCTAssertEqual(store.scope, .group("A", "I"))
    store.remove(bank)
    XCTAssertEqual(store.scope, .book("A"))
    XCTAssertEqual(store.vocabularyArticle, article.id)
    XCTAssertEqual(store.visible, [river])
    XCTAssertTrue(store.hasReadingSource)
    store.query = "ri"
    XCTAssertFalse(store.hasReadingSource)
    store.query = ""
    store.showReader("A")
    XCTAssertEqual(store.reading?.markID, article.marks[1].id)
  }

  @MainActor func testInvalidOrObsoleteTextLocationsDoNotChangeTheReader() throws {
    let store = Store(folder: folder)
    let article = story
    try store.commit(Library(entries: [bank, river], articles: [article]))
    let original = try XCTUnwrap(store.origins(river).first)
    store.openReading(original)
    for range in [
      NSRange(location: NSNotFound, length: 1),
      NSRange(location: 1, length: Int.max), NSRange(location: -1, length: 1),
    ] {
      store.openReading(ReadingPoint(articleID: article.id, selection: range))
      XCTAssertEqual(store.reading, original)
      XCTAssertNil(ReadingText.wordRange(range, in: article.text))
    }
  }

  func testDropAcceptsNumberedCompanionsButRejectsUnrelatedDictionaries() {
    let mdx = URL(filePath: "/a/sample.mdx")
    let volume = URL(filePath: "/a/Sample.2.MDD")
    XCTAssertEqual(MainWindow.importSource(for: [volume, mdx]), mdx)
    let base = URL(filePath: "/a/sample.mdd")
    XCTAssertEqual(MainWindow.importSource(for: [base, volume]), base)
    XCTAssertNil(MainWindow.importSource(for: [URL(filePath: "/a/sample.csv"), base]))
    XCTAssertNil(MainWindow.importSource(for: [mdx, URL(filePath: "/a/other.mdx")]))
    XCTAssertNil(MainWindow.importSource(for: [mdx, URL(filePath: "/a/other.mdd")]))
    XCTAssertNil(MainWindow.importSource(for: [mdx, URL(filePath: "/b/sample.mdd")]))
  }

  func testDictionaryReaderReusesStatementsAcrossHitsMissesAndEquivalentSpellings() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = folder.appending(path: "small.tsv")
    try "cafe\u{301}\tcoffee\nsea\twater\nsea\tlarge amount\n"
      .write(to: source, atomically: true, encoding: .utf8)
    _ = try Reference.importTSV(source, into: folder)
    let reader = try XCTUnwrap(Reference.DictionaryReader(folder.appending(path: "small.sqlite")))
    for _ in 0..<3 {
      XCTAssertEqual(reader.lookup("café"), ["coffee"])
      XCTAssertEqual(reader.lookup("cafe\u{301}"), ["coffee"])
      XCTAssertTrue(reader.lookup("missing").isEmpty)
      XCTAssertEqual(reader.lookup("Sea"), ["water", "large amount"])
    }
  }
}
