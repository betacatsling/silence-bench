import SwiftUI
import UniformTypeIdentifiers

extension Store {
  func notebookSource(_ entry: Entry) -> NotebookExcerpt {
    if let point = origins(entry).first, let article = self.article(point.articleID),
      let mark = article.marks.first(where: { $0.id == point.markID })
    {
      return article.excerpt(for: mark, entry: entry)
    }
    return .from(entry)
  }

  func readExcerpt(_ source: NotebookExcerpt) {
    guard let id = source.articleID, let article = self.article(id), let r = source.range,
      r.location >= 0, r.location < article.text.utf16.count, r.length > 0,
      r.length <= article.text.utf16.count - r.location,
      Range(r, in: article.text) != nil
    else { return }
    chooseReadingArticle(article)
    openReading(
      ReadingPoint(
        articleID: id, markID: article.marks.first(where: { $0.range == r })?.id, selection: r))
  }

  func addArticles(_ articles: [ReadingArticle]) throws {
    try repository.addArticles(articles)
    objectWillChange.send()
  }

  private func saveReading(_ article: ReadingArticle, adding card: Entry? = nil) throws {
    try repository.save(article, adding: card)
    if !studying && (card != nil || vocabularyArticle == article.id) {
      refreshBrowser()
    } else {
      objectWillChange.send()
    }
  }

  func origins(_ entry: Entry) -> [ReadingPoint] { repository.reading.origins(of: entry.id) }

  func articles(in book: String) -> [ReadingArticle] { repository.articles(in: book) }

  func hasArticles(in book: String) -> Bool { repository.reading.hasArticles(in: book) }

  func chooseReadingArticle(_ article: ReadingArticle) {
    if !studying {
      if let vocabularyArticle, vocabularyArticle != article.id { clearArticleFilter() }
      let groups = article.cardIDs.compactMap { entry($0)?[.group] }.filter { !$0.isEmpty }
      let currentGroup: String? =
        if case .group(let book, let group) = scope, book == article.book, groups.contains(group) {
          group
        } else { nil }
      selectReadingScope(
        (currentGroup ?? groups.first).map { .group(article.book, $0) } ?? .book(article.book))
    }
    openReading(ReadingPoint(articleID: article.id))
  }

  func showReader(_ book: String) {
    let articles = self.articles(in: book)
    if let first = articles.first {
      if scope.book != book { selectReadingScope(.book(book)) }
      let selected = current
      // Keep the article list in place behind the reader. Rebuilding the entire
      // book on each round trip would also move its scroll position.
      if let id = vocabularyArticle, let article = articles.first(where: { $0.id == id }) {
        openReading(
          ReadingPoint(
            articleID: id, markID: article.marks.first(where: { $0.entryID == selected?.id })?.id))
        return
      }
      if case .group = scope, let selected, selected.book == book,
        let point = origins(selected).first
      {
        openReading(point)
        return
      }
      let last = history.lastArticle(in: book)
      let article = articles.first { $0.id == last } ?? first
      openReading(ReadingPoint(articleID: article.id))
    } else if library.entries.contains(where: {
      $0.book == book && !$0[Entry.sourcePathKey].isEmpty
    }) {
      linkSources(book)
    } else {
      chooseArticles(book)
    }
  }

  func linkSources(_ book: String) {
    guard !importingBook else { return }
    let folders =
      (studyDefaults ?? .standard).dictionary(forKey: SourceLinks.key) as? [String: String]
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
    let existing = Set(articles(in: book).map(\.path))
    let entries = library.entries.filter { $0.book == book }
    importReading {
      try ReadingImport.linked(book: book, entries: entries, folder: folder, excluding: existing)
    }
  }

  func chooseArticles(_ book: String? = nil) {
    guard !importingBook else { return }
    let name = book ?? scope.book ?? L("我的阅读", "Reading")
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
        let fresh = result.filter { article in
          !library.reading.contains {
            $0.book == article.book && $0.title == article.title && $0.text == article.text
              && $0.path == article.path
          }
        }
        guard let first = fresh.first else {
          throw Problem(L("没有新的文章。", "No new articles."))
        }
        try addArticles(fresh)
        if scope.book != first.book { selectReadingScope(.book(first.book)) }
        openReading(ReadingPoint(articleID: first.id))
      } catch { self.error = error.localizedDescription }
    }
  }

  /// A click is only a lookup. The explicit add action records the location and
  /// the study card in one transaction. Never merge ambiguous senses by spelling.
  func highlight(in id: UUID, mark: ReadingMark) throws {
    guard var article = self.article(id) else { throw Problem(L("找不到原文。", "Article not found.")) }
    if let existing = article.marks.first(where: { $0.range == mark.range }) {
      openReading(ReadingPoint(articleID: id, markID: existing.id))
      return
    }
    guard mark.range.location >= 0, mark.range.location < article.text.utf16.count,
      mark.range.length > 0, mark.range.length <= article.text.utf16.count - mark.range.location,
      Range(mark.range, in: article.text) != nil, article.string(mark.range) == mark.word
    else { throw Problem("Invalid selection") }
    var updated = mark
    let key = mark.word.normal
    let matches = library.entries.filter { $0.book == article.book && $0.word.normal == key }
    let card = matches.count == 1 ? matches[0] : article.entry(for: mark)
    updated.entryID = card.id
    article.marks.append(updated)
    article.sortMarks()
    try saveReading(article, adding: matches.count == 1 ? nil : card)
    openReading(ReadingPoint(articleID: id, markID: mark.id))
  }

  func unmark(in id: UUID, mark: ReadingMark) throws {
    guard var article = self.article(id) else { return }
    article.marks.removeAll { $0.id == mark.id }
    try saveReading(article)
    openReading(ReadingPoint(articleID: id))
  }
}
