import Foundation

enum Lexicon {
  private static let rows: [[String: String]] = {
    guard let url = Bundle.main.url(forResource: "Dictionary", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let records = try? JSONDecoder().decode([[String: String]].self, from: data)
    else { return [] }
    return records
  }()

  static let books = BuiltInBook.catalog(from: rows)

  private static let index = Dictionary(
    rows.map { ($0[.word] ?? "", $0) }, uniquingKeysWith: { first, _ in first })

  static func fill(_ entry: Entry) -> Entry {
    guard let row = index[entry.word.normal] else { return entry }
    var result = entry
    for field in [EntryField.ipa, .meaning, .definition] where entry[field].clean.isEmpty {
      result[field] = row[field] ?? ""
    }
    return result
  }
}

/// The Chinese book name is the stable identifier used by existing libraries.
struct BuiltInBook: Identifiable {
  let name: String
  let englishName: String
  let rows: [[String: String]]
  var id: String { name }

  static func catalog(from rows: [[String: String]]) -> [Self] {
    func tagged(_ name: String, _ englishName: String, _ tag: Substring) -> Self {
      Self(
        name: name, englishName: englishName,
        rows: rows.filter {
          $0[.tags]?.split(separator: " ").contains(tag) == true
        })
    }

    return [
      Self(name: "高频英语 3000", englishName: "English Top 3000", rows: Array(rows.prefix(3000))),
      tagged("大学英语四级", "CET-4", "cet4"),
      tagged("大学英语六级", "CET-6", "cet6"),
      tagged("考研英语", "Graduate Entrance English", "ky"),
      tagged("雅思", "IELTS", "ielts"),
      tagged("托福", "TOEFL", "toefl"),
      tagged("GRE", "GRE", "gre"),
    ]
  }
}
