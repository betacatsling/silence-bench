import Foundation
import SQLite3

/// Single owner. The store only publishes a change after the database commits it.
final class LibraryDatabase {
  private let db: OpaquePointer
  private let encoder = JSONEncoder()
  private let decoder = JSONDecoder()
  private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  private static let version: Int32 = 2
  private static let articleTable =
    "CREATE TABLE articles(id TEXT PRIMARY KEY NOT NULL, content BLOB NOT NULL)"

  init(folder: URL) throws {
    let files = FileManager.default
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: "Library.sqlite")
    var connection: OpaquePointer?
    let result = sqlite3_open_v2(
      url.path, &connection, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
    guard result == SQLITE_OK, let connection else {
      let message = String(cString: sqlite3_errmsg(connection))
      sqlite3_close(connection)
      throw Problem(message)
    }
    db = connection
    sqlite3_busy_timeout(db, 1500)
    try execute("PRAGMA journal_mode=WAL")
    try execute("PRAGMA synchronous=FULL")
    let version = try statement("PRAGMA user_version") { stmt in
      guard sqlite3_step(stmt) == SQLITE_ROW else { throw failure }
      return sqlite3_column_int(stmt, 0)
    }
    switch version {
    case 0:
      // Read the old file first. An interrupted migration retries on the next launch.
      let file = folder.appending(path: "Library.json")
      let initial = files.fileExists(atPath: file.path) ? try Library.read(file) : Library()
      try transaction {
        try execute(
          """
          CREATE TABLE entries(id TEXT PRIMARY KEY NOT NULL, content BLOB NOT NULL);
          CREATE TABLE ratings(term TEXT PRIMARY KEY NOT NULL, content BLOB NOT NULL);
          """)
        try execute(Self.articleTable)
        try insert(initial)
        try execute("PRAGMA user_version=2")
      }
    case 1:
      try transaction {
        try execute(Self.articleTable)
        try execute("PRAGMA user_version=2")
      }
    case Self.version: break
    default: throw Problem("Unsupported library version: \(version)")
    }
  }

  deinit { sqlite3_close(db) }

  func load() throws -> Library {
    // Read and consume flags in one snapshot. A failed write leaves both
    // the original bookmarks and all personal notes intact for a retry.
    try transaction(immediate: false) {
      var library = try readLibrary()
      let migrated = try library.migrateBookmarks()
      var saved = Set<String>()
      for i in migrated {
        let entry = library.entries[i]
        try update(entry)
        let key = entry.word.normal
        if saved.insert(key).inserted, let item = library.notebook?[key] {
          try setRating(item.word, stars: item.stars, excerpts: item.excerpts)
        }
      }
      return library
    }
  }

  private func readLibrary() throws -> Library {
    var library = Library()
    try read("SELECT id, content FROM entries ORDER BY rowid", as: Entry.self) { key, entry in
      guard key == entry.id.uuidString else { throw Problem("Invalid entry identifier") }
      library.entries.append(entry)
    }
    try read("SELECT term, content FROM ratings", as: NotebookWord.self) { key, word in
      guard word.id == key, !key.isEmpty, (1...5).contains(word.stars) else {
        throw Problem("Invalid personal rating")
      }
      if library.notebook == nil { library.notebook = [:] }
      library.notebook?[key] = word
    }
    var articles = [ReadingArticle]()
    try read("SELECT id, content FROM articles ORDER BY rowid", as: ReadingArticle.self) {
      key, article in
      guard key == article.id.uuidString else { throw Problem("Invalid article identifier") }
      articles.append(article)
    }
    if !articles.isEmpty { library.articles = articles }
    try library.validateReading()
    return library
  }

  /// Bulk changes (import, restore, remove) replace the whole library atomically.
  @discardableResult
  func replace(with incoming: Library) throws -> Library {
    var library = incoming
    try library.validateReading()
    _ = try library.migrateBookmarks()
    try transaction {
      try execute("DELETE FROM entries; DELETE FROM ratings; DELETE FROM articles")
      try insert(library)
    }
    return library
  }

  func writeEntry(_ entry: Entry, inserting: Bool, notebookChanges: [NotebookWord]) throws {
    func writeCard() throws {
      if inserting { try insert(entry) } else { try update(entry) }
    }
    if notebookChanges.isEmpty { return try writeCard() }
    try transaction {
      try writeCard()
      for item in notebookChanges {
        try setRating(item.word, stars: item.stars, excerpts: item.excerpts)
      }
    }
  }

  func insert(_ entry: Entry) throws {
    try statement("INSERT INTO entries VALUES(?1, ?2)") {
      try write($0, key: entry.id.uuidString, value: entry)
    }
  }

  func update(_ entry: Entry) throws {
    try statement("UPDATE entries SET content=?2 WHERE id=?1") {
      try write($0, key: entry.id.uuidString, value: entry)
      guard sqlite3_changes(db) == 1 else { throw Problem("Entry is missing") }
    }
  }

  func setRating(_ word: String, stars: Int, excerpts: [NotebookExcerpt]? = nil) throws {
    guard !word.normal.isEmpty, (0...5).contains(stars) else { throw Problem("Invalid rating") }
    if stars == 0 {
      try statement("DELETE FROM ratings WHERE term=?1") {
        try bind(word.normal, to: $0)
        guard sqlite3_step($0) == SQLITE_DONE else { throw failure }
      }
    } else {
      try statement("INSERT OR REPLACE INTO ratings VALUES(?1, ?2)") {
        try write(
          $0, key: word.normal,
          value: NotebookWord(word: word.clean, stars: stars, excerpts: excerpts))
      }
    }
  }

  private func insert(_ library: Library) throws {
    try insertArticles(library.reading)
    try statement("INSERT INTO entries VALUES(?1, ?2)") { stmt in
      for e in library.entries { try write(stmt, key: e.id.uuidString, value: e) }
    }
    try statement("INSERT INTO ratings VALUES(?1, ?2)") { stmt in
      for (term, word) in library.notebook ?? [:] { try write(stmt, key: term, value: word) }
    }
  }

  private func insertArticles(_ articles: [ReadingArticle]) throws {
    try statement("INSERT INTO articles VALUES(?1, ?2)") { stmt in
      for article in articles { try write(stmt, key: article.id.uuidString, value: article) }
    }
  }

  func addArticles(_ articles: [ReadingArticle]) throws {
    try transaction { try insertArticles(articles) }
  }

  func save(_ article: ReadingArticle, adding card: Entry? = nil) throws {
    try transaction {
      if let card { try insert(card) }
      try statement("UPDATE articles SET content=?2 WHERE id=?1") {
        try write($0, key: article.id.uuidString, value: article)
        guard sqlite3_changes(db) == 1 else { throw Problem("Article is missing") }
      }
    }
  }

  private func read<T: Decodable>(_ sql: String, as type: T.Type, each: (String, T) throws -> Void)
    throws
  {
    try statement(sql) { stmt in
      while true {
        let status = sqlite3_step(stmt)
        if status == SQLITE_DONE { return }
        guard status == SQLITE_ROW, let id = sqlite3_column_text(stmt, 0),
          let p = sqlite3_column_blob(stmt, 1)
        else { throw failure }
        let data = Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, 1)))
        try each(String(cString: id), decoder.decode(type, from: data))
      }
    }
  }
  private func write<T: Encodable>(_ stmt: OpaquePointer, key: String, value: T) throws {
    sqlite3_reset(stmt)
    try bind(key, to: stmt)
    let data = try encoder.encode(value)
    let status = data.withUnsafeBytes {
      sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32($0.count), Self.transient)
    }
    guard status == SQLITE_OK, sqlite3_step(stmt) == SQLITE_DONE else { throw failure }
  }
  private func bind(_ key: String, to stmt: OpaquePointer) throws {
    guard !key.utf8.contains(0),
      sqlite3_bind_text(stmt, 1, key.precomposedStringWithCanonicalMapping, -1, Self.transient)
        == SQLITE_OK
    else { throw failure }
  }
  private func statement<T>(_ sql: String, _ use: (OpaquePointer) throws -> T) throws -> T {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { throw failure }
    defer { sqlite3_finalize(stmt) }
    return try use(stmt)
  }
  private func transaction<T>(immediate: Bool = true, _ body: () throws -> T) throws -> T {
    try execute(immediate ? "BEGIN IMMEDIATE" : "BEGIN")
    do {
      let result = try body()
      try execute("COMMIT")
      return result
    } catch {
      try? execute("ROLLBACK")
      throw error
    }
  }
  private func execute(_ sql: String) throws {
    guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure }
  }
  private var failure: Problem { Problem(String(cString: sqlite3_errmsg(db))) }
}
