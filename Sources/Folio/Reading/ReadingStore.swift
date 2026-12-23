import SwiftUI
import UniformTypeIdentifiers

struct ReadingPoint: Hashable {
  var articleID: UUID
  var markID: UUID?
  var selection: NSRange?
}

extension Store {
  func notebookSource(_ e: Entry) -> NotebookExcerpt {
    if let point = origins(e).first, let a = article(point.articleID),
      let mark = a.marks.first(where: { $0.id == point.markID })
    {
      return a.excerpt(for: mark, entry: e)
    }
    return .from(e)
  }

  func readExcerpt(_ source: NotebookExcerpt) {
    guard let id = source.articleID, let a = article(id), let r = source.range,
      r.location >= 0, r.location < a.text.utf16.count, r.length > 0,
      r.length <= a.text.utf16.count - r.location,
      Range(r, in: a.text) != nil
    else { return }
    chooseReadingArticle(a)
    reading = ReadingPoint(
      articleID: id, markID: a.marks.first(where: { $0.range == r })?.id, selection: r)
  }

  func article(_ id: UUID) -> ReadingArticle? {
    library.reading.first { $0.id == id }
  }

  func origins(_ entry: Entry) -> [ReadingPoint] {
    library.reading.filter { $0.book == entry.book }.flatMap { article in
      article.marks.filter { $0.entryID == entry.id }.map {
        ReadingPoint(articleID: article.id, markID: $0.id)
      }
    }
  }

  func chooseReadingArticle(_ a: ReadingArticle) {
    if !studying {
      let groups = a.cardIDs.compactMap { entry($0)?["group"] }.filter { !$0.isEmpty }
      let currentGroup: String? =
        if case .group(let book, let group) = scope, book == a.book, groups.contains(group) {
          group
        } else { nil }
      scope = (currentGroup ?? groups.first).map { .group(a.book, $0) } ?? .book(a.book)
    }
    reading = ReadingPoint(articleID: a.id)
  }

  func showReader(_ book: String) {
    let articles = library.reading.filter { $0.book == book }
    if let first = articles.first {
      if scope?.book != book { scope = .book(book) }
      let filtered = vocabularyArticle
      let selected = current
      clearArticleFilter()
      if let id = filtered, let a = articles.first(where: { $0.id == id }) {
        reading = ReadingPoint(
          articleID: id, markID: a.marks.first(where: { $0.entryID == selected?.id })?.id)
        return
      }
      if case .group = scope, let selected, let point = origins(selected).first {
        reading = point
        return
      }
      let last = UserDefaults.standard.string(forKey: "reading.\(book)")
      let article = articles.first { $0.id.uuidString == last } ?? first
      reading = ReadingPoint(articleID: article.id)
    } else if library.entries.contains(where: { $0.book == book && !$0["原文路径"].isEmpty }) {
      linkSources(book)
    } else {
      chooseArticles(book)
    }
  }

  func linkSources(_ book: String) {
    guard !importingBook else { return }
    let folders = UserDefaults.standard.dictionary(forKey: SourceLinks.key) as? [String: String]
    let folder: URL
    if let path = folders?[book], FileManager.default.fileExists(atPath: path) {
      folder = URL(fileURLWithPath: path, isDirectory: true)
    } else {
      let panel = NSOpenPanel()
      panel.canChooseFiles = false
      panel.canChooseDirectories = true
      panel.message = L(
        "选择导入词书时的文件夹，用它定位原文。", "Select the original vocabulary folder to locate sources.")
      guard panel.runModal() == .OK, let url = panel.url else { return }
      folder = url
    }
    let existing = Set(library.reading.filter { $0.book == book }.map(\.path))
    let entries = library.entries.filter { $0.book == book }
    importReading {
      try ReadingImport.linked(book: book, entries: entries, folder: folder, excluding: existing)
    }
  }

  func chooseArticles(_ book: String? = nil) {
    guard !importingBook else { return }
    let name = book ?? scope?.book ?? L("我的阅读", "Reading")
    let picker = NSOpenPanel()
    picker.allowsMultipleSelection = true
    picker.allowedContentTypes = ["md", "markdown", "txt"].compactMap {
      UTType(filenameExtension: $0)
    }
    picker.message = L(
      "将文章导入「\(name)」 · Markdown 或 UTF-8 文本", "Import Markdown or UTF-8 text into “\(name)”")
    guard picker.runModal() == .OK else { return }
    let urls = picker.urls
    importReading {
      try urls.map { try ReadingImport.parse(file: $0, book: name) }
    }
  }

  private func importReading(_ build: @escaping @Sendable () throws -> [ReadingArticle]) {
    importingBook = true
    Task {
      defer { importingBook = false }
      do {
        let result = try await Task.detached(priority: .userInitiated, operation: build).value
        let fresh = result.filter { a in
          !library.reading.contains {
            $0.book == a.book && $0.title == a.title && $0.text == a.text && $0.path == a.path
          }
        }
        guard let first = fresh.first else {
          throw Problem(L("没有新的文章。", "No new articles."))
        }
        try addArticles(fresh)
        if !studying && scope?.book != first.book { scope = .book(first.book) }
        reading = ReadingPoint(articleID: first.id)
      } catch { self.error = error.localizedDescription }
    }
  }

  /// A click is only a lookup. The explicit add action records the location and
  /// the study card in one transaction. Never merge ambiguous senses by spelling.
  func highlight(in id: UUID, mark: ReadingMark) throws {
    guard var a = article(id) else { throw Problem(L("找不到原文。", "Article not found.")) }
    if let existing = a.marks.first(where: { $0.range == mark.range }) {
      reading = ReadingPoint(articleID: id, markID: existing.id)
      return
    }
    guard mark.range.location >= 0, mark.range.location < a.text.utf16.count,
      mark.range.length > 0, mark.range.length <= a.text.utf16.count - mark.range.location,
      Range(mark.range, in: a.text) != nil, a.string(mark.range) == mark.word
    else { throw Problem("Invalid selection") }
    var updated = mark
    let key = mark.word.normal
    let matches = library.entries.filter { $0.book == a.book && $0.word.normal == key }
    let card = matches.count == 1 ? matches[0] : a.entry(for: mark)
    updated.entryID = card.id
    a.marks.append(updated)
    a.sortMarks()
    try saveReading(a, adding: matches.count == 1 ? nil : card)
    reading = ReadingPoint(articleID: id, markID: mark.id)
  }

  func unmark(in id: UUID, mark: ReadingMark) throws {
    guard var a = article(id) else { return }
    a.marks.removeAll { $0.id == mark.id }
    try saveReading(a)
    reading = ReadingPoint(articleID: id)
  }
}
