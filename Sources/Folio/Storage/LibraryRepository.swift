import Foundation

/// One owner for the database, its in-memory snapshot and its derived indexes.
/// Every mutation commits before changing the snapshot. No UI, preferences or navigation here.
final class LibraryRepository {
  enum Backup: String {
    case restore = "BeforeRestore"
    case removal = "BeforeRemoval"
  }
  enum Change { case entry, structure }

  let folder: URL
  private let connection: Result<LibraryDatabase, Error>
  private(set) var library: Library
  private(set) var index: LibraryIndex
  private(set) var now: Date
  private(set) var reading: ReadingIndex
  var books: [String] { reading.books }

  init(folder: URL, now: Date = Date()) {
    self.folder = folder
    self.now = now
    do {
      let database = try LibraryDatabase(folder: folder)
      library = try database.load()
      connection = .success(database)
    } catch {
      // Never let an empty fallback overwrite a library we could not read.
      library = Library()
      connection = .failure(error)
    }
    index = LibraryIndex(entries: library.entries, now: now)
    reading = ReadingIndex(library.reading, vocabularyBooks: index.books)
  }

  var loadError: Error? {
    if case .failure(let error) = connection { return error }
    return nil
  }

  func articles(in book: String) -> [ReadingArticle] {
    reading.positions(in: book).map { library.reading[$0] }
  }

  func entry(_ id: UUID) -> Entry? { index[id].map { library.entries[$0] } }
  func article(_ id: UUID) -> ReadingArticle? { reading.positions[id].map { library.reading[$0] } }

  func count(_ scope: Scope) -> Int {
    scope == .notebook ? library.notebook?.count ?? 0 : index.totals[scope] ?? 0
  }

  func matching(_ scope: Scope, query: String = "", articleID: UUID? = nil) -> [Entry] {
    if let articleID {
      guard let article = article(articleID), article.book == scope.book else { return [] }
      let key = LibraryIndex.fold(query.clean)
      return article.cardIDs.compactMap { id in
        guard let position = index[id], index.matches(position, foldedQuery: key) else {
          return nil
        }
        return library.entries[position]
      }
    }
    return index.matching(library.entries, scope: scope, query: query, now: now)
  }

  func advance(to date: Date) {
    now = date
    index.advance(to: date)
  }

  func backup(_ reason: Backup) throws {
    _ = try connection.get()
    try library.save(to: folder.appending(path: "\(reason.rawValue)-\(UUID()).json"))
  }

  func replace(with next: Library) throws {
    library = try connection.get().replace(with: next)
    now = Date()
    index = LibraryIndex(entries: library.entries, now: now)
    reading = ReadingIndex(library.reading, vocabularyBooks: index.books)
  }

  func put(_ entry: Entry, notebookChanges: [NotebookWord] = []) throws -> Change {
    guard let position = index[entry.id] else {
      try connection.get().writeEntry(entry, inserting: true, notebookChanges: notebookChanges)
      for item in notebookChanges { library.apply(item) }
      appendCommitted(entry)
      return .structure
    }
    let old = library.entries[position]
    if old.book != entry.book || old[.group] != entry[.group] {
      var next = library
      if old.book != entry.book { next.detachMarks(for: old) }
      next.entries[position] = entry
      for item in notebookChanges { next.apply(item) }
      try replace(with: next)
      return .structure
    }
    try connection.get().writeEntry(entry, inserting: false, notebookChanges: notebookChanges)
    for item in notebookChanges { library.apply(item) }
    now = Date()
    index.update(at: position, from: old, to: entry, now: now)
    library.entries[position] = entry
    return .entry
  }

  private func appendCommitted(_ entry: Entry) {
    library.entries.append(entry)
    now = Date()
    index.append(entry, now: now)
    // A book's first card can move it ahead of article-only books.
    if count(.book(entry.book)) == 1 {
      reading = ReadingIndex(library.reading, vocabularyBooks: index.books)
    }
  }

  func save(_ item: NotebookWord) throws {
    try connection.get().setRating(item.word, stars: item.stars, excerpts: item.excerpts)
    library.apply(item)
  }

  func addArticles(_ incoming: [ReadingArticle]) throws {
    guard !incoming.isEmpty else { return }
    for article in incoming { try article.validate { entry($0)?.book } }
    try connection.get().addArticles(incoming)
    library.articles = library.reading + incoming
    reading = ReadingIndex(library.reading, vocabularyBooks: index.books)
  }

  func save(_ article: ReadingArticle, adding card: Entry?) throws {
    guard let position = reading.positions[article.id],
      article.book == library.reading[position].book, article.text == library.reading[position].text
    else { throw Problem("Article changed or missing") }
    try article.validate { id in
      if let card, card.id == id { return card.book }
      return entry(id)?.book
    }
    try connection.get().save(article, adding: card)
    let old = library.reading[position]
    library.articles?[position] = article
    reading.replaceMarks(from: old, with: article)
    if let card { appendCommitted(card) }
  }
}

private extension Library {
  mutating func apply(_ item: NotebookWord) {
    if notebook == nil { notebook = [:] }
    notebook?[item.id] = item.stars == 0 ? nil : item
  }
}
