import Foundation

struct ReadingPoint: Hashable {
  let articleID: UUID
  var markID: UUID?
  var selection: NSRange?
}

/// Immutable between article edits. Keep all occurrences in the article's reading
/// order so that rendering one card does not rescan the entire collection.
struct ReadingIndex {
  private(set) var books: [String]
  private(set) var positions: [UUID: Int] = [:]
  private var byBook: [String: [Int]] = [:]
  private var byEntry: [UUID: [ReadingPoint]] = [:]

  init(_ articles: [ReadingArticle], vocabularyBooks: [String]) {
    books = vocabularyBooks
    var known = Set(books)
    for (position, article) in articles.enumerated() {
      positions[article.id] = position
      if known.insert(article.book).inserted { books.append(article.book) }
      byBook[article.book, default: []].append(position)
      for mark in article.marks {
        guard let id = mark.entryID else { continue }
        byEntry[id, default: []].append(ReadingPoint(articleID: article.id, markID: mark.id))
      }
    }
  }

  func origins(of entry: UUID) -> [ReadingPoint] { byEntry[entry] ?? [] }
  func hasArticles(in book: String) -> Bool { byBook[book] != nil }
  func positions(in book: String) -> [Int] { byBook[book] ?? [] }
}
