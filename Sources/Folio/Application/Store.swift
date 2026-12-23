import FSRS
import SwiftUI

@MainActor
final class Store: NSObject, ObservableObject {
  private(set) var library = Library()
  private var database: LibraryDatabase?
  private var index = LibraryIndex(entries: [])
  var books: [String] { index.books }
  var groups: [String: [String]] { index.groups }
  var nextDue: Date? { index.nextDue }
  func count(_ scope: Scope) -> Int {
    scope == .notebook ? library.notebook?.count ?? 0 : index.totals[scope] ?? 0
  }
  private func writableDatabase() throws -> LibraryDatabase {
    guard let database else {
      throw Problem(L("请先检查本地词库文件。", "Check the local library file first."))
    }
    return database
  }
  @Published var scope: Scope? = .all {
    didSet {
      if scope != oldValue {
        query = ""
        if scope == .notebook { notebookFilter = 0 }
        refresh(reset: true)
      }
    }
  }
  @Published var selection: UUID?
  @Published var notebookFilter = 0 { didSet { refreshNotebook() } }
  @Published var notebookSelection: String?
  private(set) var marked = [NotebookWord]()
  func refreshNotebook() {
    marked = library.markedWords(stars: notebookFilter, query: query)
    if !marked.contains(where: { $0.id == notebookSelection }) {
      notebookSelection = marked.first?.id
    }
  }
  func mark(_ word: String, _ stars: Int) {
    do {
      try writableDatabase().setRating(word, stars: stars)
      objectWillChange.send()
      library.mark(word, stars: stars)
      if scope == .notebook { refreshNotebook() }
    } catch { self.error = error.localizedDescription }
  }
  @Published var query = "" { didSet { if oldValue != query { refresh() } } }
  @Published var panel: Panel?
  @Published var error: String?
  @Published var removing: Entry?
  @Published var removingBook: String?
  @Published var now = Date()
  var visible = [Entry]()
  @Published var studying = false
  @Published var runID = UUID()
  @Published var queue = [UUID]()
  @Published var position = 0
  @Published var shortcuts = Shortcuts.load() {
    didSet { shortcuts.save() }
  }
  @Published var settingsTab = 0
  @Published var dictionaries = DictionaryOrder.load() {
    didSet { UserDefaults.standard.set(dictionaries, forKey: DictionaryOrder.key) }
  }
  @Published var indexing = false
  @Published var importingBook = false
  var current: Entry? {
    if studying {
      guard queue.indices.contains(position) else { return nil }
      guard let i = index[queue[position]] else { return nil }
      return library.entries[i]
    }
    guard let selection, let i = index[selection] else { return nil }
    return library.entries[i]
  }
  var bookTitle: String { scope?.book ?? scope?.title ?? L("全部单词", "All Words") }
  var studyTitle: String {
    if !query.clean.isEmpty { return bookTitle + L(" · 搜索结果", " · Search results") }
    if case .group(_, let g) = scope { return g }
    return bookTitle
  }
  func browse() {
    if let e = current { selection = e.id }
    studying = false
    refresh()
  }
  func openBook(_ b: String, group: String? = nil) {
    query = ""
    scope = group.map { .group(b, $0) } ?? .book(b)
    start()
  }
  let voicePlayer = VoicePlayer()
  @Published var uiLanguage = UserDefaults.standard.string(forKey: "uiLanguage") ?? "zh" {
    didSet { UserDefaults.standard.set(uiLanguage, forKey: "uiLanguage") }
  }
  var uiLocale: Locale { Locale(identifier: uiLanguage == "en" ? "en_US" : "zh_Hans_CN") }
  @Published var accentCode = UserDefaults.standard.string(forKey: "accentCode") ?? "US" {
    didSet { UserDefaults.standard.set(accentCode, forKey: "accentCode") }
  }
  @Published var speed = UserDefaults.standard.object(forKey: "voiceRate") as? Double ?? 1.0 {
    didSet { UserDefaults.standard.set(speed, forKey: "voiceRate") }
  }
  override convenience init() { self.init(folder: Library.folder) }
  init(folder: URL) {
    super.init()
    do {
      let storage = try LibraryDatabase(folder: folder)
      library = try storage.load()
      database = storage
      index = LibraryIndex(entries: library.entries, now: now)
      if let b = UserDefaults.standard.string(forKey: "studyBook"), books.contains(b) {
        if let g = UserDefaults.standard.string(forKey: "studyGroup"),
          groups[b]?.contains(g) == true
        {
          scope = .group(b, g)
        } else {
          scope = .book(b)
        }
      } else if let last = UserDefaults.standard.string(forKey: "last"),
        let uuid = UUID(uuidString: last),
        let e = library.entries.first(where: { $0.id == uuid })
      {
        scope = .book(e.book)
      } else if let first = books.first {
        scope = .book(first)
      }
      refresh(reset: true)
      if let id = UserDefaults.standard.string(forKey: "last"), let uuid = UUID(uuidString: id),
        visible.contains(where: { $0.id == uuid })
      {
        selection = uuid
      } else if let first = visible.first(where: { $0.starred }) {
        selection = first.id
      }
    } catch {
      self.error =
        L("无法读取词库，已停止写入。", "Unable to read the library. Changes are disabled. ")
        + error.localizedDescription
    }
  }
  func filteredEntries() -> [Entry] {
    index.matching(library.entries, scope: scope, query: query, now: now)
  }
  func refresh(reset: Bool = false) {
    visible = filteredEntries()
    if scope == .notebook {
      selection = nil
      refreshNotebook()
      return
    }
    if reset || !visible.contains(where: { $0.id == selection }) { selection = visible.first?.id }
  }

  func tick() {
    now = Date()
    index.advance(to: now)
    if scope == .due { refresh() }
  }

  func commit(_ next: Library) throws {
    try writableDatabase().replace(with: next)
    now = Date()
    library = next
    index = LibraryIndex(entries: next.entries, now: now)
    if let scope, scope.book != nil, count(scope) == 0 { self.scope = .all } else { refresh() }
  }

  func put(_ entry: Entry) throws {
    guard let i = index[entry.id] else {
      var next = library
      next.entries.append(entry)
      try commit(next)
      return
    }
    let old = library.entries[i]
    if old.book != entry.book || old["group"] != entry["group"] {
      var next = library
      next.entries[i] = entry
      try commit(next)
      return
    }
    try writableDatabase().update(entry)
    now = Date()
    index.update(at: i, from: old, to: entry, now: now)
    // A running session resolves its frozen IDs through the index. Refresh the list on exit.
    if studying { visible = [] }
    library.entries[i] = entry
    if !studying || position + 1 >= queue.count { refresh() }
  }
  func star(_ e: Entry) {
    var x = e
    x["star"] = x.starred ? "0" : "1"
    do { try put(x) } catch { self.error = error.localizedDescription }
  }
  func removeBook(_ b: String) {
    do {
      try library.save(to: Library.folder.appending(path: "BeforeRemoval-\(UUID()).json"))
      var lib = library
      lib.entries.removeAll { $0.book == b }
      try commit(lib)
    } catch { self.error = error.localizedDescription }
  }
  func remove(_ e: Entry) {
    do {
      var lib = library
      lib.entries.removeAll { $0.id == e.id }
      try commit(lib)
    } catch {
      self.error = error.localizedDescription
    }
  }
  func speak(_ text: String, accent: String? = nil) {
    voicePlayer.play(text, code: accent ?? accentCode, speed: speed)
  }
  func new(_ word: String = "") {
    var e = Entry(book: scope?.book ?? "我的生词", data: ["word": word])
    if case .group(_, let g) = scope { e["group"] = g }
    panel = .create(e)
  }
  func start() {
    guard scope != .notebook else { return }
    tick()
    refresh()
    let count = UserDefaults.standard.integer(forKey: "batch")
    if let book = scope?.book {
      UserDefaults.standard.set(book, forKey: "studyBook")
      if case .group(_, let g) = scope {
        UserDefaults.standard.set(g, forKey: "studyGroup")
      } else {
        UserDefaults.standard.removeObject(forKey: "studyGroup")
      }
    }
    queue = StudyPlan.queue(from: visible, now: now, limit: count > 0 ? count : 20)
    position = 0
    runID = UUID()
    studying = true
  }
  @objc func collect(
    _ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
  ) {
    guard let s = board.string(forType: .string)?.clean, !s.isEmpty else { return }
    guard panel == nil else {
      error.pointee = L(
        "请先关闭 \(appDisplayName) 中打开的面板。", "Close the open panel in \(appDisplayName) first."
      ) as NSString
      return
    }
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
    panel = .create(Entry(book: "我的生词", data: ["word": s]))
  }
}
