import CoreServices
import Foundation
import SQLite3

enum Reference {
  static let system = "系统词典"
  static let wordnet = "WordNet"
  static let folder = Library.folder.appending(path: "Dictionaries")
  static var custom: [String] {
    let list =
      (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
      ?? []
    return list.filter { $0.pathExtension == "sqlite" && !$0.lastPathComponent.hasPrefix(".") }.map
    { $0.deletingPathExtension().lastPathComponent }.sorted()
  }
  static func sourceURL(_ name: String) -> URL? {
    if name == wordnet { return Bundle.main.url(forResource: "WordNet", withExtension: "sqlite") }
    guard !name.contains("/"), !name.isEmpty else { return nil }
    return folder.appending(path: name + ".sqlite")
  }
  static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  /// One read-only connection per source per search, including redirects,
  /// pronoun variants and phrase components. Never share a statement across tasks.
  final class DictionaryReader {
    private let db: OpaquePointer
    private var statements: [String: OpaquePointer] = [:]

    init?(_ url: URL) {
      var connection: OpaquePointer?
      guard sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
        let connection
      else {
        sqlite3_close(connection)
        return nil
      }
      db = connection
    }

    deinit {
      for statement in statements.values { sqlite3_finalize(statement) }
      sqlite3_close(db)
    }

    private func query(_ sql: String, key: String) -> OpaquePointer? {
      if statements[sql] == nil {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        statements[sql] = statement
      }
      guard let statement = statements[sql], !key.utf8.contains(0) else { return nil }
      sqlite3_reset(statement)
      guard
        sqlite3_bind_text(statement, 1, key, -1, transient)
          == SQLITE_OK
      else { return nil }
      return statement
    }

    func lookup(_ term: String) -> [String] {
      let key = term.normal.precomposedStringWithCanonicalMapping
      let rows = entries(for: key)
      guard rows.isEmpty, !key.utf8.allSatisfy({ $0 < 128 }) else { return rows }
      // Older TSV dictionaries may have stored the decomposed spelling.
      let legacy = key.decomposedStringWithCanonicalMapping
      return legacy.utf8.elementsEqual(key.utf8) ? rows : entries(for: legacy)
    }

    private func entries(for key: String) -> [String] {
      guard let stmt = query("SELECT body FROM entries WHERE term=? ORDER BY rowid", key: key)
      else { return [] }
      var result = [String]()
      while sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) {
        result.append(String(cString: text))
      }
      return result
    }

    func blob(_ sql: String, key: String) -> Data? {
      guard let stmt = query(sql, key: key.precomposedStringWithCanonicalMapping),
        sqlite3_step(stmt) == SQLITE_ROW,
        let p = sqlite3_column_blob(stmt, 0)
      else { return nil }
      return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, 0)))
    }
  }

  static func lookup(_ term: String, in url: URL) -> [String] {
    DictionaryReader(url)?.lookup(term) ?? []
  }
  static func importTSV(_ url: URL, into directory: URL = folder) throws -> (String, Int) {
    let name = url.deletingPathExtension().lastPathComponent.clean
    guard !name.isEmpty, !name.hasPrefix("."), ![system, wordnet, "ECDICT"].contains(name) else {
      throw Problem("请更换文件名。")
    }
    let dest = directory.appending(path: name + ".sqlite")
    let stage = directory.appending(path: "." + UUID().uuidString + ".tmp")
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    guard !fm.fileExists(atPath: dest.path) else { throw Problem("同名词典已存在，请先修改文件名。") }
    let raw = try String(contentsOf: url, encoding: .utf8)
    var db: OpaquePointer?
    var stmt: OpaquePointer?
    defer {
      sqlite3_finalize(stmt)
      sqlite3_close(db)
      try? fm.removeItem(at: stage)
    }
    func run(_ sql: String) throws {
      guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
        throw Problem("创建词典索引失败，请检查磁盘空间。")
      }
    }
    guard sqlite3_open(stage.path, &db) == SQLITE_OK else { throw Problem("无法创建词典文件。") }
    try run("BEGIN; CREATE TABLE entries(term TEXT, body TEXT);")
    guard sqlite3_prepare_v2(db, "INSERT INTO entries VALUES(?,?)", -1, &stmt, nil) == SQLITE_OK
    else { throw Problem("无法写入词典。") }
    var count = 0
    var line = 0
    for row in raw.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }) {
      line += 1
      if row.isEmpty { continue }
      let pair = row.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
      let word = String(pair[0]).replacingOccurrences(of: "\u{feff}", with: "").normal
      guard pair.count == 2, !word.isEmpty, !row.utf8.contains(0), !String(pair[1]).clean.isEmpty
      else {
        throw Problem("第 \(line) 行需要用制表符分开词头和释义。")
      }
      let meaning = String(pair[1]).clean.replacingOccurrences(of: "\\n", with: "\n")
      if line == 1 && ["word", "单词", "词头"].contains(word)
        && ["meaning", "definition", "释义"].contains(meaning.normal)
      {
        continue
      }
      sqlite3_reset(stmt)
      sqlite3_bind_text(stmt, 1, word.precomposedStringWithCanonicalMapping, -1, transient)
      sqlite3_bind_text(stmt, 2, meaning, -1, transient)
      guard sqlite3_step(stmt) == SQLITE_DONE else { throw Problem("无法写入第 \(line) 行。") }
      count += 1
    }
    guard count > 0 else { throw Problem("未找到有效释义。") }
    try run("CREATE INDEX by_term ON entries(term); COMMIT;")
    sqlite3_finalize(stmt)
    stmt = nil
    sqlite3_close(db)
    db = nil
    try fm.moveItem(at: stage, to: dest)
    return (name, count)
  }
  static func read(_ term: String, source: String, reader: DictionaryReader?) -> [String] {
    let t = term.clean
    guard !t.isEmpty else { return [] }
    if source == system {
      let range = CFRange(location: 0, length: t.utf16.count)
      guard let result = DCSCopyTextDefinition(nil, t as CFString, range) else { return [] }
      let d: String = result.takeRetainedValue() as String
      return d.replacingOccurrences(
        of:
          "([①-⑳]|[A-Z]\\. (?:noun|verb|adjective|adverb|intransitive|transitive)|PHRASAL VERBS|PHRASES)",
        with: "\n$1", options: .regularExpression
      )
      .replacingOccurrences(of: "▸", with: "\n▸ ").components(separatedBy: "\n").map(\.clean).filter
      { !$0.isEmpty }
    }
    return reader?.lookup(t) ?? []
  }
  static func components(_ word: String) -> [String] {
    let parts = word.normal.split(separator: " ").map(String.init)
    guard parts.count > 1 else { return [] }
    let skip = [
      "in", "the", "her", "to", "i", "for", "of", "a", "your", "at", "on", "out", "someone", "it",
      "off", "up", "be", "but",
    ]
    var seen = Set(skip)
    return parts.filter { seen.insert($0).inserted }
  }
}
