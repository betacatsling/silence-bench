import FSRS
import Foundation

extension String {
  var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var normal: String {
    let folded = clean.lowercased()
    guard !folded.utf8.allSatisfy({ $0 < 128 }) else { return folded }
    return folded.replacingOccurrences(of: "’", with: "'")
  }
}
struct Entry: Codable, Identifiable, Equatable {
  // A Markdown extension column, kept outside the ordered CSV schema.
  static let sourcePathKey = "原文路径"
  var id = UUID()
  var book: String
  var data: [String: String]
  var card: Card?
  subscript(_ field: EntryField) -> String {
    get { self[field.rawValue] }
    set { self[field.rawValue] = newValue }
  }
  subscript(_ key: String) -> String {
    get { data[key] ?? "" }
    set { data[key] = newValue.isEmpty ? nil : newValue }
  }
  var word: String { self[.word] }
  var starred: Bool {
    guard let value = data[.star] else { return false }
    return ["1", "true", "★", "是", "yes", "⭐"].contains(value.normal)
  }
  var key: [String] { [book, self[.group], word.normal, self[.scene]] }
  var extra: [String] { data.keys.filter { EntryField(rawValue: $0) == nil }.sorted() }
  // Do not let the iteration order of dictionary fields manufacture a phrase.
  var searchable: String { data.values.joined(separator: "\u{0}") }
  func due(_ date: Date) -> Bool { card.map { $0.due <= date } ?? false }
}
struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ s: String) { errorDescription = s }
}

struct NotebookWord: Codable, Identifiable, Equatable {
  let word: String
  let stars: Int
  var excerpts: [NotebookExcerpt]?
  var id: String { word.normal }

  func saved(_ source: NotebookExcerpt) -> NotebookExcerpt? {
    excerpts?.first { $0.sameLocation(as: source) }
  }
}

/// Personal reading notes are independent of the shared dictionary and FSRS cards.
struct NotebookExcerpt: Codable, Identifiable, Equatable {
  var id = UUID()
  var articleID: UUID?
  var range: NSRange?
  var entryID: UUID?
  var source = ""
  var example = ""
  var translation = ""
  var meaning = ""
  var note = ""

  func sameLocation(as other: Self) -> Bool {
    if articleID != nil || other.articleID != nil {
      return articleID == other.articleID && range == other.range
    }
    return entryID == other.entryID
  }

  static func from(_ e: Entry) -> NotebookExcerpt {
    NotebookExcerpt(
      entryID: e.id,
      source: [e.book, e[.source], e[.scene]].filter { !$0.isEmpty }.joined(separator: " · "),
      example: e[.example], translation: e[.translation], meaning: e[.meaning], note: e[.note])
  }
}
