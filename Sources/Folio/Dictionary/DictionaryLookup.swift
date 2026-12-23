import Foundation

struct DictionaryLookup: Sendable {
  let head: String
  let rows: [String]
  let archive: URL?
  let related: Bool

  /// Resolve only within the selected dictionary. Keep the user's phrase as the rating key.
  static func resolve(term: String, source: String) -> DictionaryLookup {
    let parts = Reference.components(term)
    let keys = [term] + parts
    if source != Reference.system, source != Reference.wordnet,
      let url = Reference.sourceURL(source),
      Reference.isMDict(url)
    {
      for key in keys {
        if let article = Reference.article(key, in: url) {
          let same = article.head.replacingOccurrences(of: "_", with: " ").normal == term.normal
          return DictionaryLookup(
            head: article.head, rows: [article.html], archive: url, related: !same)
        }
      }
    } else {
      for key in keys {
        let lines = Reference.read(key, source: source)
        guard let first = lines.first else { continue }
        if key == term, !parts.isEmpty, source == Reference.system,
          !first.normal.hasPrefix(term.normal + " "), first.normal != term.normal
        {
          let head = String(first.prefix { $0 != "|" && $0 != " " })
          return DictionaryLookup(head: head, rows: lines, archive: nil, related: true)
        }
        return DictionaryLookup(head: key, rows: lines, archive: nil, related: key != term)
      }
    }
    return DictionaryLookup(head: term, rows: [], archive: nil, related: false)
  }
}
