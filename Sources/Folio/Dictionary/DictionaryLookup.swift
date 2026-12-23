import Foundation

struct DictionaryLookup: Sendable {
  enum Match: Int, Sendable {
    case related, example, phrase, entry
  }
  let source: String
  let head: String
  let rows: [String]
  let archive: URL?
  let match: Match
  let focus: [String]?

  struct Entry: Sendable {
    let head: String
    let rows: [String]
  }

  /// Use one result per dictionary. Never let a component hide a full phrase in another source.
  static func search(term: String, sources: [String]) -> [DictionaryLookup] {
    var hits: [DictionaryLookup] = []
    for source in sources {
      if Task.isCancelled { return [] }
      let url = Reference.sourceURL(source)
      let archive = url.flatMap {
        source != Reference.system && source != Reference.wordnet && Reference.isMDict($0)
          ? $0 : nil
      }
      let hit = resolve(term: term, source: source, archive: archive) { key in
        if let archive {
          guard let article = Reference.article(key, in: archive) else { return nil }
          return Entry(head: article.head, rows: [article.html])
        }
        let rows = Reference.read(key, source: source)
        guard let first = rows.first else { return nil }
        if source == Reference.system, key.contains(" "),
          !first.normal.hasPrefix(key.normal + " "), first.normal != key.normal
        {
          return Entry(head: String(first.prefix { $0 != "|" && $0 != " " }), rows: rows)
        }
        return Entry(head: key, rows: rows)
      }
      if let hit { hits.append(hit) }
    }
    return ranked(hits)
  }

  static func ranked(_ hits: [DictionaryLookup]) -> [DictionaryLookup] {
    // An indexed phrase and a definition inside an entry are equally useful. Preserve user order.
    hits.filter { $0.match == .entry || $0.match == .phrase }
      + hits.filter { $0.match == .example } + hits.filter { $0.match == .related }
  }

  static func resolve(term: String, source: String, archive: URL?, read: (String) -> Entry?)
    -> DictionaryLookup?
  {
    let key = term.split(whereSeparator: \.isWhitespace).joined(separator: " ").normal
    guard !key.isEmpty else { return nil }
    let locator = key.contains(" ") ? PhraseLocator(key) : nil
    let templates = source == Reference.system ? [] : locator?.templates ?? []
    var seen = Set<String>()
    var best: DictionaryLookup?
    var bestScore = -1
    for candidate in [key] + templates + Reference.components(key) {
      if Task.isCancelled { return nil }
      guard let entry = read(candidate), let first = entry.rows.first else { continue }
      let head = entry.head.normal.replacingOccurrences(of: "_", with: " ")
      guard !head.isEmpty, seen.insert(head).inserted else { continue }
      if head == key || templates.contains(head) {
        return DictionaryLookup(
          source: source, head: head, rows: entry.rows, archive: archive,
          match: .entry, focus: nil)
      }
      let focus =
        archive == nil
        ? locator?.plain(entry.rows, wordNet: source == Reference.wordnet) : locator?.html(first)
      let score = focus?.score ?? 0
      guard score > bestScore else { continue }
      bestScore = score
      best = DictionaryLookup(
        source: source, head: head, rows: entry.rows, archive: archive,
        match: focus == nil ? .related : score == 1 ? .example : .phrase, focus: focus?.rows)
      if score == 3 { break }
    }
    return best
  }
}
