import Foundation

/// Selection and filtering are kept together so changing scope can't leave a stale list.
/// Search results are materialized only while browsing, never on every study answer.
struct LibraryBrowser {
  private(set) var scope: Scope = .all
  private(set) var query = ""
  private(set) var articleID: UUID?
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
    articleID = nil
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
    _ article: ReadingArticle, selected: UUID?,
    in repository: LibraryRepository
  ) {
    if scope.book != article.book { scope = .book(article.book) }
    if articleID != article.id || !query.isEmpty {
      articleID = article.id
      query = ""
      refresh(in: repository, reset: true)
    }
    if let selected, visible.contains(where: { $0.id == selected }) { selection = selected }
  }

  mutating func clearArticle(in repository: LibraryRepository) {
    articleID = nil
    refresh(in: repository)
  }

  mutating func beginStudy() {
    // Release the array shared with the repository before the first single-card edit.
    visible = []
  }

  mutating func refresh(in repository: LibraryRepository, reset: Bool = false) {
    if let articleID, repository.article(articleID)?.book != scope.book { self.articleID = nil }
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
      if reset || !visible.contains(where: { $0.id == selection }) { selection = visible.first?.id }
    }
  }

  mutating func reconcile(in repository: LibraryRepository, renamed: Scope? = nil) {
    if let renamed { scope = renamed }
    if let book = scope.book, repository.count(scope) == 0,
      !repository.books.contains(book) || scope != .book(book)
    {
      select(.all, in: repository)
    } else {
      refresh(in: repository)
    }
  }

  mutating func restore(
    _ saved: StudyLocation?, fallback: Scope, last: UUID?,
    in repository: LibraryRepository
  ) {
    scope = saved?.scope ?? fallback
    query = saved?.query ?? ""
    articleID = saved?.articleID
    notebookFilter = scope == .notebook ? saved?.filter ?? 0 : 0
    notebookSelection = saved?.notebookWord
    refresh(in: repository)
    if let last, visible.contains(where: { $0.id == last }) {
      selection = last
    } else if let first = visible.first(where: { $0.starred }) {
      selection = first.id
    }
  }
}
