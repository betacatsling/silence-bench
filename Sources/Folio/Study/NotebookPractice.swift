import Foundation

/// Snapshot filtered spellings once. Edits to ratings never change the card
/// under the reader, and even a matching book entry carries no schedule here.
struct NotebookPractice {
  let cards: [Entry]

  init(words: [NotebookWord], entries: [Entry]) {
    var wanted = Set(words.map(\.id))
    var context: [String: Entry] = [:]
    for entry in entries {
      if wanted.isEmpty { break }
      let key = entry.word.normal
      if wanted.remove(key) != nil { context[key] = entry }
    }
    cards = words.map { item in
      if let excerpt = item.excerpts?.first { return excerpt.card(word: item.word) }
      let source = context[item.id]
      var data = source?.data ?? [:]
      data["word"] = item.word
      return Entry(id: source?.id ?? UUID(), book: source?.book ?? "", data: data)
    }
  }
}
