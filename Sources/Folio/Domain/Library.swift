import Foundation

struct Library: Codable {
  // Personal stars belong to a spelling, independent of any study card or dictionary.
  var notebook: [String: NotebookWord]?
  func personalStars(_ word: String) -> Int { notebook?[word.normal]?.stars ?? 0 }
  mutating func mark(_ word: String, stars: Int) {
    let key = word.normal
    guard !key.isEmpty, (0...5).contains(stars) else { return }
    if stars == 0 {
      notebook?.removeValue(forKey: key)
      return
    }
    if notebook == nil { notebook = [:] }
    let existing = notebook?[key]
    notebook?[key] = NotebookWord(
      word: existing?.word ?? word.clean, stars: stars, excerpts: existing?.excerpts)
  }
  func markedWords(stars: Int, query: String) -> [NotebookWord] {
    let key = query.clean
    return (notebook ?? [:]).values.filter {
      (stars == 0 || $0.stars == stars)
        && (key.isEmpty || $0.word.localizedCaseInsensitiveContains(key))
    }.sorted { a, b in a.stars != b.stars ? a.stars > b.stars : a.id < b.id }
  }

  var entries: [Entry] = []
  var articles: [ReadingArticle]?
  var reading: [ReadingArticle] { articles ?? [] }
  var isEmpty: Bool { entries.isEmpty && reading.isEmpty && (notebook?.isEmpty ?? true) }
  static let folder: URL = {
    let id = Bundle.main.bundleIdentifier ?? ""
    if id.hasSuffix(".FolioPreview") { return URL.applicationSupportDirectory.appending(path: id) }
    return URL.applicationSupportDirectory.appending(
      path: id.hasSuffix(".FolioQA") ? "FolioQA" : "Folio")
  }()
  static let file = folder.appending(path: "Library.sqlite")
  func save(to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }
  static func read(_ url: URL) throws -> Library {
    try decode(Data(contentsOf: url))
  }
  static func decode(_ data: Data) throws -> Library {
    let lib = try JSONDecoder().decode(Library.self, from: data)
    guard Set(lib.entries.map(\.id)).count == lib.entries.count else {
      throw Problem("文件中有重复的卡片编号。")
    }
    if let notes = lib.notebook,
      !notes.allSatisfy({
        $0.key == $0.value.id && !$0.key.isEmpty && (1...5).contains($0.value.stars)
      })
    {
      throw Problem("单词本中有无效的星级或词头。")
    }
    try lib.validateReading()
    return lib
  }

  /// Consume each existing sense once, in source order. The preview and the
  /// write path both compute targets against the current library.
  private func mergeTargets(for incoming: [Entry]) -> [Int?] {
    var indices = Dictionary(grouping: entries.indices.reversed(), by: { entries[$0].key })
    return incoming.map { indices[$0.key]?.popLast() }
  }

  func matchedCount(for incoming: [Entry]) -> Int {
    mergeTargets(for: incoming).count { $0 != nil }
  }

  mutating func merge(_ incoming: [Entry], update: Bool) {
    let targets = mergeTargets(for: incoming)
    for (row, target) in zip(incoming, targets) {
      if let target {
        if update { entries[target].data.merge(row.data) { _, value in value } }
      } else {
        var added = row
        added.id = UUID()
        entries.append(added)
      }
    }
  }
}
