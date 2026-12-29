import Foundation

extension Library {
  /// Consume the legacy flag exactly once. Run after article validation so
  /// linked passages can be copied safely, including on restore and import.
  mutating func migrateBookmarks() throws -> [Int] {
    let positions = entries.indices.filter { entries[$0].starred }
    guard !positions.isEmpty else { return [] }
    let ids = Set(positions.map { entries[$0].id })
    var passages: [UUID: [(ReadingArticle, ReadingMark)]] = [:]
    for article in reading {
      for mark in article.marks {
        if let id = mark.entryID, ids.contains(id) {
          passages[id, default: []].append((article, mark))
        }
      }
    }

    if notebook == nil { notebook = [:] }
    for i in positions {
      let entry = entries[i]
      let key = entry.word.normal
      guard !key.isEmpty else { throw Problem("Cannot migrate a bookmark without a word") }
      var item = notebook?[key] ?? NotebookWord(word: entry.word.clean, stars: 1)
      var snippets = item.excerpts ?? []
      if let links = passages[entry.id] {
        for (article, mark) in links {
          var source = article.excerpt(for: mark, entry: entry)
          guard !snippets.contains(where: { $0.sameLocation(as: source) }) else { continue }
          if source.meaning.isEmpty { source.meaning = entry[.meaning] }
          if source.note.isEmpty { source.note = entry[.note] }
          if source.translation.isEmpty && source.example == entry[.example] {
            source.translation = entry[.translation]
          }
          snippets.append(source)
        }
      } else {
        let source = NotebookExcerpt.from(entry)
        if item.saved(source) == nil { snippets.append(source) }
      }
      item.excerpts = snippets
      notebook?[key] = item
      entries[i][.star] = ""
    }
    return positions
  }
}
