import Foundation

/// Offsets are UTF-16 in an immutable reading copy, shared by Foundation and NSTextView.
struct ReadingMark: Identifiable, Codable, Equatable {
  var id = UUID()
  var range: NSRange
  var entryID: UUID?
  var word: String
}

struct ReadingArticle: Identifiable, Codable, Equatable {
  struct Style: Codable, Equatable {
    enum Kind: String, Codable { case title, heading, speaker, aside, divider, image, emphasis }
    var range: NSRange
    var kind: Kind
    var image: Data?
  }

  var id = UUID()
  var book: String
  let title: String
  let source: String
  let path: String
  let text: String
  let styles: [Style]
  var marks: [ReadingMark] = []
  /// Optional aligned translations keyed by the paragraph's UTF-16 start.
  var translations: [Int: String]?

  func translation(for range: NSRange) -> String {
    guard let translations else { return "" }
    let body = text as NSString
    let first = body.paragraphRange(for: NSRange(location: range.location, length: 0))
    if NSMaxRange(range) <= NSMaxRange(first) { return translations[first.location] ?? "" }
    return translations.keys.filter { $0 >= first.location && $0 < NSMaxRange(range) }
      .sorted().compactMap { translations[$0] }.joined(separator: "\n")
  }

  func excerpt(for mark: ReadingMark, entry: Entry?) -> NotebookExcerpt {
    let translated = translation(for: mark.range)
    let original = entry.flatMap { e in
      !path.isEmpty && e[Entry.sourcePathKey] == path
        && e[.example].contains("**" + string(mark.range) + "**")
        ? e : nil
    }
    let label = [book, title, scene(at: mark.range.location)].filter { !$0.isEmpty }.joined(
      separator: " · ")
    return NotebookExcerpt(
      articleID: id, range: mark.range, entryID: entry?.id, source: label,
      example: example(for: mark),
      translation: translated.isEmpty ? (original?[.translation] ?? "") : translated,
      meaning: original?[.meaning] ?? "", note: original?[.note] ?? "")
  }

  var cardIDs: [UUID] {
    var seen = Set<UUID>()
    return marks.compactMap(\.entryID).filter { seen.insert($0).inserted }
  }

  func string(_ range: NSRange) -> String { (text as NSString).substring(with: range) }

  func scene(at offset: Int) -> String {
    if let heading = styles.last(where: { $0.kind == .heading && $0.range.location <= offset }) {
      return string(heading.range)
    }
    if path.contains("/Keys/") {
      let n = styles.filter { $0.kind == .divider && $0.range.location < offset }.count + 1
      return "第 \(n) 条"
    }
    return ""
  }

  func example(for mark: ReadingMark) -> String {
    let body = text as NSString
    let paragraph = body.paragraphRange(for: mark.range)
    let prefix = string(
      NSRange(location: paragraph.location, length: mark.range.location - paragraph.location))
    let suffix = string(
      NSRange(
        location: NSMaxRange(mark.range), length: NSMaxRange(paragraph) - NSMaxRange(mark.range)))
    return (prefix + "**" + string(mark.range) + "**" + suffix).clean
  }

  func entry(for mark: ReadingMark) -> Entry {
    Entry(
      book: book,
      data: [
        "word": mark.word,
        "example": example(for: mark),
        "translation": translation(for: mark.range),
        "group": title, "source": source, "scene": scene(at: mark.range.location),
        Entry.sourcePathKey: path,
      ].filter { !$0.value.isEmpty })
  }

  mutating func sortMarks() {
    marks.sort {
      if $0.range.location == $1.range.location { return $0.range.length < $1.range.length }
      return $0.range.location < $1.range.location
    }
  }

  /// The highlighted spelling may differ from the dictionary headword. Constrain
  /// repeated quotes by scene or numbered passage before keeping multiple occurrences.
  mutating func connect(_ entries: [Entry]) {
    let body = text as NSString
    for entry in entries {
      let parts = entry[.example].components(separatedBy: "**")
      guard parts.count == 3, !parts[1].isEmpty else { continue }
      let quote = parts.joined()
      var hits: [NSRange] = []
      var from = 0
      while from < body.length {
        let hit = body.range(
          of: quote, options: .literal, range: NSRange(location: from, length: body.length - from))
        guard hit.location != NSNotFound else { break }
        hits.append(
          NSRange(location: hit.location + parts[0].utf16.count, length: parts[1].utf16.count))
        from = NSMaxRange(hit)
      }
      if hits.count > 1 {
        let name = entry[.scene].components(separatedBy: "　·").first?.clean ?? ""
        if !name.isEmpty { hits = hits.filter { scene(at: $0.location) == name } }
      }
      for range in hits {
        marks.append(ReadingMark(range: range, entryID: entry.id, word: entry.word))
      }
    }
    sortMarks()
  }

  func contains(_ range: NSRange) -> Bool {
    contains(range, length: text.utf16.count)
  }

  private func contains(_ range: NSRange, length: Int) -> Bool {
    return range.location >= 0 && range.location < length && range.length > 0
      && range.length <= length - range.location && Range(range, in: text) != nil
  }

  func validate(bookForCard: (UUID) -> String?) throws {
    let length = text.utf16.count
    guard !book.clean.isEmpty, !title.clean.isEmpty, !text.clean.isEmpty, !path.hasPrefix("/"),
      Set(marks.map(\.id)).count == marks.count,
      marks.allSatisfy({ mark in
        contains(mark.range, length: length) && !mark.word.clean.isEmpty
          && (mark.entryID.map { bookForCard($0) == book } ?? false)
      }),
      styles.allSatisfy({
        contains($0.range, length: length) && ($0.kind != .image || $0.range.length == 1)
      })
    else { throw Problem("Invalid article or highlight: \(title)") }
  }
}

extension Library {
  func validateReading() throws {
    guard !reading.isEmpty else { return }
    let cards = Dictionary(
      entries.map { ($0.id, $0.book) }, uniquingKeysWith: { first, _ in first })
    guard Set(reading.map(\.id)).count == reading.count else {
      throw Problem("Duplicate article ID")
    }
    for article in reading { try article.validate { cards[$0] } }
  }

  mutating func detachMarks(for entry: Entry) {
    guard articles != nil else { return }
    for i in reading.indices where reading[i].marks.contains(where: { $0.entryID == entry.id }) {
      articles?[i].marks.removeAll { $0.entryID == entry.id }
    }
  }
}
