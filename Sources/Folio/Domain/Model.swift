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
  var id: String { word.normal }
}
