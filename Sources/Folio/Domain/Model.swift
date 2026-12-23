import FSRS
import Foundation

extension String {
  var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var normal: String { clean.lowercased().replacingOccurrences(of: "’", with: "'") }
}
struct Entry: Codable, Identifiable, Equatable {
  var id = UUID()
  var book: String
  var data: [String: String]
  var card: Card?
  subscript(_ key: String) -> String {
    get { data[key] ?? "" }
    set { data[key] = newValue.isEmpty ? nil : newValue }
  }
  var word: String { self["word"] }
  var starred: Bool { ["1", "true", "★", "是", "yes", "⭐"].contains(self["star"].normal) }
  var key: [String] { [book, self["group"], word.normal, self["scene"]] }
  var extra: [String] { data.keys.filter { !fields.contains($0) }.sorted() }
  var searchable: String { data.values.joined(separator: " ") }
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

  func card(word: String) -> Entry {
    Entry(
      id: id, book: "单词本",
      data: [
        "word": word, "source": source, "example": example, "translation": translation,
        "meaning": meaning, "note": note,
      ].filter { !$0.value.isEmpty })
  }

  static func from(_ e: Entry) -> NotebookExcerpt {
    NotebookExcerpt(
      entryID: e.id,
      source: [e.book, e["source"], e["scene"]].filter { !$0.isEmpty }.joined(separator: " · "),
      example: e["example"], translation: e["translation"], meaning: e["meaning"], note: e["note"])
  }
}
