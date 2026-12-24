import Foundation

struct SheetData {
  enum Column: Hashable {
    case original
    case ignore
    case field(EntryField)

    init(header: String) {
      self = EntryField.matching(header).map(Self.field) ?? .original
    }

    func key(header: String) -> String? {
      switch self {
      case .original: header
      case .ignore: nil
      case .field(let field): field.rawValue
      }
    }
  }

  var headers: [String]
  var rows: [[String]]
  var mapping: [Column]
  var name: String
  var firstIsHeader = true
  var raw: [[String]]?
  var backup: Library?
  var sourceFolder: URL?
  init(_ dictionaries: [[String: String]], name: String) {
    let keys = Set(dictionaries.flatMap { $0.keys })
    let h = EntryField.keys.filter(keys.contains) + keys.subtracting(EntryField.keys).sorted()
    headers = h
    rows = dictionaries.map { d in h.map { d[$0] ?? "" } }
    mapping = h.map(Column.init)
    self.name = name
  }
  mutating func configure(_ header: Bool) {
    guard let raw, let first = raw.first else { return }
    firstIsHeader = header
    let width = raw.map(\.count).max() ?? 0
    headers = (0..<width).map { i in
      header && i < first.count && !first[i].clean.isEmpty ? first[i].clean : "列 \(i+1)"
    }
    if header {
      mapping = headers.map(Column.init)
      // CSV exports put custom keys after the standard header. Keep even
      // aliases such as "notes" intact when importing our own export.
      if headers.starts(with: EntryField.keys) {
        for index in headers.indices.dropFirst(EntryField.keys.count) { mapping[index] = .original }
      }
    } else {
      let fields = EntryField.allCases
      mapping = headers.indices.map { fields.indices.contains($0) ? .field(fields[$0]) : .original }
    }
    if !mapping.contains(.field(.word)), !mapping.isEmpty { mapping[0] = .field(.word) }
    rows = Array(raw.dropFirst(header ? 1 : 0))
  }
  func build() throws -> [Entry] {
    if let backup { return backup.entries }
    let keys = zip(mapping, headers).map { $0.key(header: $1) }
    let used = keys.compactMap { $0 }.filter { !$0.isEmpty }
    guard used.contains(EntryField.word.rawValue), Set(used).count == used.count,
      !name.clean.isEmpty
    else {
      throw Problem("请填写词库名称，指定单词列，并检查重复映射。")
    }
    return rows.compactMap { row in
      var d = [String: String]()
      for (key, value) in zip(keys, row) {
        guard let key, !key.isEmpty else { continue }
        let text = value.clean
        if !text.isEmpty { d[key] = text }
      }
      guard d[.word] != nil else { return nil }
      return Entry(book: name.clean, data: d)
    }
  }
  static func parse(_ url: URL) throws -> SheetData {
    let title = url.deletingPathExtension().lastPathComponent
    if url.hasDirectoryPath || url.pathExtension.lowercased() == "md" {
      var urls =
        url.hasDirectoryPath
        ? try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
          .filter {
            $0.pathExtension.lowercased() == "md"
              && $0.lastPathComponent.lowercased() != "readme.md"
          }.sorted { $0.path < $1.path } : [url]
      let numbered = urls.filter {
        $0.lastPathComponent.range(of: "^[0-9]+-", options: .regularExpression) != nil
      }
      var titleForImport = url.hasDirectoryPath ? url.lastPathComponent : title
      if url.hasDirectoryPath, !numbered.isEmpty,
        let readme = try? String(contentsOf: url.appending(path: "README.md"), encoding: .utf8),
        let heading = readme.split(whereSeparator: { $0.isNewline }).first(where: {
          $0.hasPrefix("# ")
        })
      {
        titleForImport = String(heading.dropFirst(2)).clean
        // Collections with numbered chapters may also contain generated index pages.
        let indexes = Set(["az.md", "coverage.md", "sources.md"])
        urls.removeAll { indexes.contains($0.lastPathComponent.lowercased()) }
      }
      let all = try urls.flatMap { try markdown(String(contentsOf: $0, encoding: .utf8)) }
      guard !all.isEmpty else { throw Problem("没有找到以 ## 开头的词条或 Markdown 词表。") }
      var sheet = SheetData(all, name: titleForImport)
      sheet.sourceFolder = url.hasDirectoryPath ? url : url.deletingLastPathComponent()
      return sheet
    }
    let data = try Data(contentsOf: url)
    if url.pathExtension.lowercased() == "json" {
      let obj = try JSONSerialization.jsonObject(with: data)
      let dict = obj as? [String: Any]
      if let entries = dict?["entries"] as? [[String: Any]],
        entries.isEmpty
          || entries.contains(where: { $0["data"] != nil && $0["id"] != nil && $0["book"] != nil })
      {
        let lib = try Library.decode(data)
        var s = SheetData(lib.entries.map(\.data), name: title)
        s.backup = lib
        return s
      }
      guard let list = (dict?["words"] ?? dict?["entries"] ?? obj) as? [Any] else {
        throw Problem("需要 JSON 数组或含 words 数组的对象。")
      }
      func stringify(_ v: Any) -> String {
        if let a = v as? [Any] { return a.map(stringify).joined(separator: "\n") }
        if let o = v as? [String: Any] {
          return o.keys.sorted().map { "\($0) · \(stringify(o[$0]!))" }.joined(separator: "\n")
        }
        return v is NSNull ? "" : String(describing: v)
      }
      let records = list.compactMap { v -> [String: String]? in
        if let s = v as? String { return [EntryField.word.rawValue: s] }
        return (v as? [String: Any])?.mapValues(stringify)
      }
      return SheetData(records, name: dict?["name"] as? String ?? title)
    }
    guard let str = String(data: data, encoding: .utf8) else { throw Problem("请将文件另存为 UTF-8 后重试。") }
    let first = str.prefix { !$0.isNewline }
    let sep: Character =
      first.contains("\t") ? "\t" : (first.contains(";") && !first.contains(",") ? ";" : ",")
    var s = SheetData([], name: title)
    s.raw = try csv(str, sep)
    s.configure(s.raw?.first?.contains { EntryField.matching($0) == .word } == true)
    return s
  }

  static func csv(_ text: String, _ sep: Character) throws -> [[String]] {
    var rows = [[String]]()
    var row = [String]()
    var value = ""
    var quoted = false
    var it = text.drop(while: { $0 == "\u{FEFF}" }).makeIterator()
    var c = it.next()
    while let ch = c {
      c = it.next()
      if ch == "\"" && quoted {
        if c == "\"" {
          value.append(ch)
          c = it.next()
        } else {
          quoted = false
        }
      } else if ch == "\"" && value.isEmpty {
        quoted = true
      } else if !quoted && (ch == sep || ch.isNewline) {
        row.append(value)
        value = ""
        if ch.isNewline {
          if row.contains(where: { !$0.clean.isEmpty }) { rows.append(row) }
          row = []
        }
      } else {
        value.append(ch)
      }
    }
    if quoted { throw Problem("表格中有未闭合的双引号。") }
    if !value.isEmpty || !row.isEmpty { rows.append(row + [value]) }
    return rows
  }
  static func export(_ entries: [Entry]) -> String {
    let h = EntryField.keys + Set(entries.flatMap(\.extra)).sorted()
    func line(_ row: [String]) -> String {
      row.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(
        separator: ",")
    }
    return "\u{FEFF}" + line(h) + "\r\n"
      + entries.map { e in line(h.map { e[$0] }) }.joined(separator: "\r\n")
  }
}
