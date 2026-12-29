import Foundation

extension Scope {
  func renaming(_ book: String, to name: String) -> Scope {
    guard self.book == book else { return self }
    if case .group(_, let chapter) = self { return .group(name, chapter) }
    return .book(name)
  }
}

/// The same keys are used by previous versions. With no defaults, history is in-memory only.
final class StudyHistory {
  let defaults: UserDefaults?
  private(set) var location: StudyLocation?

  init(defaults: UserDefaults?) {
    self.defaults = defaults
    if let data = defaults?.data(forKey: "studyLocation") {
      location = try? JSONDecoder().decode(StudyLocation.self, from: data)
    }
  }

  func restore(_ browser: inout LibraryBrowser, in repository: LibraryRepository) -> Bool {
    let last = defaults?.string(forKey: "last").flatMap(UUID.init(uuidString:))
    let book = defaults?.string(forKey: "studyBook")
    let fallback: Scope
    let legacyStudy = location == nil && book.map(repository.books.contains) == true
    if let book, repository.books.contains(book) {
      if let chapter = defaults?.string(forKey: "studyGroup"),
        repository.index.groups[book]?.contains(chapter) == true
      {
        fallback = .group(book, chapter)
      } else {
        fallback = .book(book)
      }
    } else if let book = last.flatMap(repository.entry)?.book ?? repository.books.first {
      fallback = .book(book)
    } else {
      fallback = .all
    }
    if let saved = location, saved.scope == .stars {
      save(StudyLocation(
        scope: .notebook, query: saved.query, filter: 0, id: saved.id,
        notebookWord: repository.entry(saved.id)?.word.normal, active: false))
    }
    // A stale article filter must never silently broaden into a whole-book review.
    if let saved = location, let book = saved.scope.book {
      let validArticle = saved.articleID.map { repository.article($0)?.book == book } ?? true
      if !validArticle || repository.count(saved.scope) == 0
        || repository.entry(saved.id)?.book != book
      {
        location = nil
      }
    }
    browser.restore(location, fallback: fallback, last: last, in: repository)
    return legacyStudy || location?.active == true
  }

  func remember(_ session: StudySession, active: Bool, starting: Bool = false) {
    if starting {
      defaults?.set(session.source.scope.book, forKey: "studyBook")
      if case .group(_, let group) = session.source.scope {
        defaults?.set(group, forKey: "studyGroup")
      } else {
        defaults?.removeObject(forKey: "studyGroup")
      }
    }
    save(session.location(active: active))
  }

  private func save(_ point: StudyLocation) {
    location = point
    defaults?.set(try? JSONEncoder().encode(point), forKey: "studyLocation")
  }

  func rememberSelection(_ id: UUID) { defaults?.set(id.uuidString, forKey: "last") }

  func rememberArticle(_ article: ReadingArticle) {
    defaults?.set(article.id.uuidString, forKey: "reading.\(article.book)")
  }

  func lastArticle(in book: String) -> UUID? {
    defaults?.string(forKey: "reading.\(book)").flatMap(UUID.init(uuidString:))
  }

  func rename(_ book: String, to name: String) {
    if let old = location, old.scope.book == book {
      save(
        StudyLocation(
          scope: old.scope.renaming(book, to: name), query: old.query,
          filter: old.filter, id: old.id, notebookWord: old.notebookWord, active: old.active,
          articleID: old.articleID))
    }
    guard let defaults else { return }
    if defaults.string(forKey: "studyBook") == book { defaults.set(name, forKey: "studyBook") }
    var paths = defaults.dictionary(forKey: SourceLinks.key) as? [String: String] ?? [:]
    paths[name] = paths.removeValue(forKey: book)
    defaults.set(paths, forKey: SourceLinks.key)
    defaults.set(defaults.string(forKey: "reading.\(book)"), forKey: "reading.\(name)")
    defaults.removeObject(forKey: "reading.\(book)")
  }

  func reset() {
    location = nil
    for key in ["studyLocation", "studyBook", "studyGroup", "last"] {
      defaults?.removeObject(forKey: key)
    }
  }
}
