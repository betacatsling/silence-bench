import SwiftUI

enum Lexicon {
  static let rows: [[String: String]] = {
    guard let url = Bundle.main.url(forResource: "Dictionary", withExtension: "json"),
      let d = try? Data(contentsOf: url),
      let r = try? JSONDecoder().decode([[String: String]].self, from: d)
    else { return [] }
    return r
  }()
  static let index = Dictionary(
    rows.map { ($0["word"] ?? "", $0) }, uniquingKeysWith: { a, _ in a })
  static func fill(_ e: Entry) -> Entry {
    var v = e
    if let d = index[e.word.normal] {
      for k in ["ipa", "meaning", "definition"] where e[k].clean.isEmpty { v[k] = d[k] ?? "" }
    }
    return v
  }
}
