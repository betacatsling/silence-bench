import Foundation

/// Selection and filtering are kept together so changing scope can't leave a stale list.
/// Search results are materialized only while browsing, never on every study answer.
struct LibraryBrowser {
  private(set) var scope: Scope = .all
  private(set) var query = ""
  private(set) var articlePoint: ReadingPoint?
  var articleID: UUID? { articlePoint?.articleID }
  private(set) var hasReadingSource = false
  private(set) var notebookFilter = 0
  var selection: UUID?
  var notebookSelection: String?
  private(set) var visible: [Entry] = []
  private(set) var marked: [NotebookWord] = []

  var source: StudySource { StudySource(scope: scope, query: query, articleID: articleID) }

  mutating func select(_ scope: Scope, in repository: LibraryRepository) {
    guard self.scope != scope || articleID != nil else { return }
    self.scope = scope
    query = ""
    articlePoint = nil
    notebookFilter = 0
    refresh(in: repository, reset: true)
  }

  mutating func search(_ text: String, in repository: LibraryRepository) {
    query = text
    refresh(in: repository)
  }

  mutating func filterNotebook(_ stars: Int, in repository: LibraryRepository) {
    notebookFilter = stars
    refresh(in: repository)
  }

  mutating func showVocabulary(
    _ article: ReadingArticle, selected: UUID?, from point: ReadingPoint?,
    in repository: LibraryRepository
  ) {
    if scope.book != article.book { scope = .book(article.book) }
    let changed = articleID != article.id || !query.isEmpty
    articlePoint = point?.articleID == article.id ? point : ReadingPoint(articleID: article.id)
    if changed {
      query = ""
      refresh(in: repository, reset: true)
    }
    if let selected, visible.contains(where: { $0.id == selected }) { selection = selected }
  }

  mutating func clearArticle(in repository: LibraryRepository) {
    articlePoint = nil
    refresh(in: repository)
  }

  mutating func beginStudy() {
    // Release the array shared with the repository before the first single-card edit.
    visible = []
  }

  mutating func refresh(in repository: LibraryRepository, reset: Bool = false) {
    if let articleID, repository.article(articleID)?.book != scope.book { self.articlePoint = nil }
    hasReadingSource = false
    if scope == .notebook {
      visible = []
      selection = nil
      marked = repository.library.markedWords(stars: notebookFilter, query: query)
      if !marked.contains(where: { $0.id == notebookSelection }) {
        notebookSelection = marked.first?.id
      }
    } else {
      marked = []
      visible = repository.matching(scope, query: query, articleID: articleID)
      // The tab strip depends on the filter, never on which row is selected.
      if let book = scope.book, query.isEmpty {
        hasReadingSource =
          repository.reading.hasArticles(in: book)
          || visible.contains { !$0[Entry.sourcePathKey].isEmpty }
      }
      if reset || !visible.contains(where: { $0.id == selection }) { selection = visible.first?.id }
    }
  }

  mutating func reconcile(in repository: LibraryRepository, renamed: Scope? = nil) {
    if let renamed { scope = renamed }
    if let book = scope.book, repository.count(scope) == 0 {
      guard repository.books.contains(book) else {
        select(.all, in: repository)
        return
      }
      // Deleting the last card of a chapter does not delete the article.
      // Keep its filter and any remaining cards from other chapters.
      scope = .book(book)
    }
    refresh(in: repository)
  }

  mutating func restore(
    _ saved: StudyLocation?, fallback: Scope, last: UUID?,
    in repository: LibraryRepository
  ) {
    scope = saved?.scope ?? fallback
    query = saved?.query ?? ""
    articlePoint = saved?.articleID.map { ReadingPoint(articleID: $0) }
    notebookFilter = scope == .notebook ? saved?.filter ?? 0 : 0
    notebookSelection = saved?.notebookWord
    refresh(in: repository)
    if let last, visible.contains(where: { $0.id == last }) {
      selection = last
    } else if saved?.active == false, scope.book != nil,
      let last, let entry = repository.entry(last)
    {
      // Browsing can continue after pausing a filtered review. Restore the
      // newer selection without changing the saved study source or cursor.
      scope = .book(entry.book)
      query = ""
      articlePoint = nil
      selection = last
      refresh(in: repository)
    } else if let first = visible.first(where: { $0.starred }) {
      selection = first.id
    }
  }
}
