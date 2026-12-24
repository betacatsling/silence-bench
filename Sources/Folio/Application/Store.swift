import FSRS
import SwiftUI

@MainActor
final class Store: NSObject, ObservableObject {
  private(set) var library = Library()
  let folder: URL
  private var database: LibraryDatabase?
  private var index = LibraryIndex(entries: [])
  var books: [String] {
    var result = index.books
    for article in library.reading where !result.contains(article.book) {
      result.append(article.book)
    }
    return result
  }
  @Published var reading: ReadingPoint?
  @Published private(set) var vocabularyArticle: UUID?
  var groups: [String: [String]] { index.groups }
  var nextDue: Date? { index.nextDue }
  func count(_ scope: Scope) -> Int {
    scope == .notebook ? library.notebook?.count ?? 0 : index.totals[scope] ?? 0
  }
  func progress(_ book: String, group: String? = nil) -> StudyProgress {
    index.progress(book, group: group)
  }
  func breakdown(_ book: String) -> StudyBreakdown {
    index.breakdown(book, entries: library.entries, now: now)
  }
  var progressBook: String? {
    if let reading, let article = article(reading.articleID) { return article.book }
    if let book = scope?.book { return book }
    if practice == nil, let current { return current.book }
    return books.first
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
        vocabularyArticle = nil
        if scope == .notebook { notebookFilter = 0 }
        if query.isEmpty { refresh(reset: true) } else { query = "" }
      }
    }
  }
  @Published var selection: UUID?
  @Published var notebookFilter = 0 {
    didSet { if oldValue != notebookFilter { refreshNotebook() } }
  }
  @Published var notebookSelection: String?
  private(set) var marked = [NotebookWord]()
  func refreshNotebook() {
    marked = library.markedWords(stars: notebookFilter, query: query)
    if !marked.contains(where: { $0.id == notebookSelection }) {
      notebookSelection = marked.first?.id
    }
  }
  func mark(_ word: String, _ stars: Int, excerpt: NotebookExcerpt? = nil) {
    guard !word.clean.isEmpty, (0...5).contains(stars) else { return }
    let old = library.notebook?[word.normal]
    if stars == 0, let old, old.excerpts?.isEmpty == false {
      removingNotebookWord = old
      return
    }
    var item = NotebookWord(word: old?.word ?? word.clean, stars: stars, excerpts: old?.excerpts)
    if let excerpt, stars > 0, item.saved(excerpt) == nil {
      item.excerpts = [excerpt] + (item.excerpts ?? [])
    }
    guard item != old else { return }
    writeNotebook(item)
  }

  private func writeNotebook(_ item: NotebookWord) {
    do {
      try writableDatabase().setRating(item.word, stars: item.stars, excerpts: item.excerpts)
      objectWillChange.send()
      if library.notebook == nil { library.notebook = [:] }
      library.notebook?[item.id] = item.stars == 0 ? nil : item
      if scope == .notebook { refreshNotebook() }
    } catch { self.error = error.localizedDescription }
  }

  func removeNotebookWord(_ item: NotebookWord) {
    guard item == library.notebook?[item.id] else { return }
    writeNotebook(NotebookWord(word: item.word, stars: 0))
  }

  func addToNotebook(_ word: String, excerpt: NotebookExcerpt? = nil) {
    mark(word, max(1, library.personalStars(word)), excerpt: excerpt)
  }

  func setExcerpt(
    _ word: String, source: NotebookExcerpt, key: WritableKeyPath<NotebookExcerpt, String>,
    text: String
  ) {
    guard var item = library.notebook?[word.normal] else { return }
    var snippets = item.excerpts ?? []
    if let i = snippets.firstIndex(where: { $0.sameLocation(as: source) }) {
      guard snippets[i][keyPath: key] != text else { return }
      snippets[i][keyPath: key] = text
    } else {
      var added = source
      added[keyPath: key] = text
      snippets.insert(added, at: 0)
    }
    item.excerpts = snippets
    writeNotebook(item)
  }
  @Published var query = "" { didSet { if oldValue != query { refresh() } } }
  @Published var panel: Panel?
  @Published var error: String?
  @Published var removing: Entry?
  @Published var removingNotebookWord: NotebookWord?
  @Published var removingBook: String?
  @Published var now = Date()
  var visible = [Entry]()
  @Published var studying = false
  @Published var runID = UUID()
  private var stream: StudyStream?
  private var previous: (stream: StudyStream, entry: Entry, scheduled: Bool)?
  private let studyDefaults: UserDefaults?
  private var location: StudyLocation?
  private(set) var practice: NotebookPractice?
  @Published private(set) var revealed = false
  var canUndoAnswer: Bool { previous != nil }
  var position: Int { stream?.position ?? 0 }
  var canStart: Bool {
    !studying && panel == nil && !importingBook
      && (scope == .notebook ? !marked.isEmpty : !visible.isEmpty)
  }
  var selectedWord: String? {
    if reading != nil { return nil }
    if !studying && scope == .notebook {
      return notebookSelection.flatMap { library.notebook?[$0]?.word }
    }
    return current?.word
  }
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
      guard let stream else { return nil }
      if let practice {
        var card = practice.cards[stream.cursor]
        if let example = library.notebook?[card.word.normal]?.excerpts?.first(where: {
          $0.id == card.id
        }) {
          return example.card(word: card.word)
        }
        if let i = index[card.id] { card["note"] = library.entries[i]["note"] }
        return card
      }
      guard let i = index[stream.id] else { return nil }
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
    reading = nil
    vocabularyArticle = nil
    if studying { remember(active: false) }
    if let e = current {
      if practice != nil { notebookSelection = e.word.normal } else { selection = e.id }
    }
    practice = nil
    stream = nil
    previous = nil
    revealed = false
    studying = false
    refresh()
  }
  func openBook(_ b: String, group: String? = nil) {
    reading = nil
    vocabularyArticle = nil
    if studying { browse() }
    query = ""
    scope = group.map { .group(b, $0) } ?? .book(b)
    start()
  }
  let voicePlayer = VoicePlayer()
  @Published var uiLanguage = interfaceLanguage {
    didSet { UserDefaults.standard.set(uiLanguage, forKey: "uiLanguage") }
  }
  var uiLocale: Locale { Locale(identifier: uiLanguage == "en" ? "en_US" : "zh_Hans_CN") }
  @Published var accentCode = UserDefaults.standard.string(forKey: "accentCode") ?? "US" {
    didSet { UserDefaults.standard.set(accentCode, forKey: "accentCode") }
  }
  @Published var speed = UserDefaults.standard.object(forKey: "voiceRate") as? Double ?? 1.0 {
    didSet { UserDefaults.standard.set(speed, forKey: "voiceRate") }
  }
  override convenience init() { self.init(folder: Library.folder, studyDefaults: .standard) }
  init(folder: URL, studyDefaults: UserDefaults? = nil) {
    self.folder = folder
    self.studyDefaults = studyDefaults
    super.init()
    do {
      let storage = try LibraryDatabase(folder: folder)
      library = try storage.load()
      database = storage
      index = LibraryIndex(entries: library.entries, now: now)
      if let b = studyDefaults?.string(forKey: "studyBook"), books.contains(b) {
        if let g = studyDefaults?.string(forKey: "studyGroup"),
          groups[b]?.contains(g) == true
        {
          scope = .group(b, g)
        } else {
          scope = .book(b)
        }
      } else if let last = studyDefaults?.string(forKey: "last"),
        let uuid = UUID(uuidString: last),
        let e = library.entries.first(where: { $0.id == uuid })
      {
        scope = .book(e.book)
      } else if let first = books.first {
        scope = .book(first)
      }
      refresh(reset: true)
      if let id = studyDefaults?.string(forKey: "last"), let uuid = UUID(uuidString: id),
        visible.contains(where: { $0.id == uuid })
      {
        selection = uuid
      } else if let first = visible.first(where: { $0.starred }) {
        selection = first.id
      }
      if let data = studyDefaults?.data(forKey: "studyLocation"),
        let saved = try? JSONDecoder().decode(StudyLocation.self, from: data),
        saved.scope.book == nil || count(saved.scope) > 0
      {
        location = saved
        scope = saved.scope
        if scope == .notebook { notebookFilter = saved.filter }
        query = saved.query
        refresh()
        if saved.active { start() }
      } else if let book = studyDefaults?.string(forKey: "studyBook"), books.contains(book) {
        // On first launch after the upgrade, continue the previously studied book.
        start()
      }
    } catch {
      self.error =
        L("无法读取词库，已停止写入。", "Unable to read the library. Changes are disabled. ")
        + error.localizedDescription
    }
  }
  func filteredEntries() -> [Entry] {
    if let id = vocabularyArticle, let source = article(id) {
      let key = LibraryIndex.fold(query.clean)
      return source.cardIDs.compactMap { entry($0) }.filter {
        key.isEmpty || LibraryIndex.fold($0.searchable).contains(key)
      }
    }
    return index.matching(library.entries, scope: scope, query: query, now: now)
  }

  func showVocabulary(_ article: ReadingArticle, selected: UUID?) {
    if studying { browse() }
    reading = nil
    if scope?.book != article.book { scope = .book(article.book) }
    vocabularyArticle = article.id
    query = ""
    refresh(reset: true)
    if let selected, visible.contains(where: { $0.id == selected }) { selection = selected }
  }

  func clearArticleFilter() {
    guard vocabularyArticle != nil else { return }
    vocabularyArticle = nil
    refresh()
  }

  func selectLibraryScope(_ target: Scope) {
    let wasReading = reading != nil
    if studying { browse() }
    reading = nil
    clearArticleFilter()
    scope = target
    if case .book(let book) = target, count(target) == 0,
      library.reading.contains(where: { $0.book == book })
    {
      showReader(book)
      return
    }
    if wasReading, let book = target.book, let first = current,
      let point = origins(first).first, article(point.articleID)?.book == book
    {
      reading = point
    }
  }
  func refresh(reset: Bool = false) {
    visible = filteredEntries()
    if scope == .notebook {
      if selection != nil { selection = nil }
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
    if studying { browse() }
    if let point = reading, !next.reading.contains(where: { $0.id == point.articleID }) {
      reading = nil
    }
    if let id = vocabularyArticle, !next.reading.contains(where: { $0.id == id }) {
      vocabularyArticle = nil
    }
    now = Date()
    library = next
    index = LibraryIndex(entries: next.entries, now: now)
    if let scope, let book = scope.book, count(scope) == 0,
      !books.contains(book) || scope != .book(book)
    {
      self.scope = .all
    } else {
      refresh()
    }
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
      if old.book != entry.book { next.detachMarks(for: old) }
      next.entries[i] = entry
      try commit(next)
      return
    }
    try writableDatabase().update(entry)
    now = Date()
    index.update(at: i, from: old, to: entry, now: now)
    // Avoid copying the entire visible array on every answer. Rebuild it on exit.
    if studying { visible = [] }
    library.entries[i] = entry
    if !studying { refresh() }
  }
  // Resolve the original row again so a practice card or an old draft can never
  // replace the entry's scheduling data, spelling or bookmark.
  func setNote(_ value: String, for id: UUID) throws {
    if let practice, let card = practice.cards.first(where: { $0.id == id }),
      let source = library.notebook?[card.word.normal]?.excerpts?.first(where: { $0.id == id })
    {
      setExcerpt(card.word, source: source, key: \.note, text: value.clean)
      return
    }
    guard let i = index[id] else {
      throw Problem(L("找不到原词条，无法保存笔记。", "The original entry could not be found."))
    }
    var entry = library.entries[i]
    let note = value.clean
    guard entry["note"] != note else { return }
    entry["note"] = note
    try put(entry)
  }

  func entry(_ id: UUID) -> Entry? { index[id].map { library.entries[$0] } }

  func addArticles(_ incoming: [ReadingArticle]) throws {
    guard !incoming.isEmpty else { return }
    let cards = Dictionary(uniqueKeysWithValues: library.entries.map { ($0.id, $0.book) })
    for article in incoming { try article.validate(cards: cards) }
    try writableDatabase().addArticles(incoming)
    objectWillChange.send()
    library.articles = library.reading + incoming
  }

  func saveReading(_ article: ReadingArticle, adding card: Entry? = nil) throws {
    guard let i = library.reading.firstIndex(where: { $0.id == article.id }),
      article.book == library.reading[i].book, article.text == library.reading[i].text
    else { throw Problem(L("原文章已变更。", "The article has changed.")) }
    var cards = Dictionary(uniqueKeysWithValues: library.entries.map { ($0.id, $0.book) })
    if let card { cards[card.id] = card.book }
    try article.validate(cards: cards)
    try writableDatabase().save(article, adding: card)
    objectWillChange.send()
    library.articles?[i] = article
    if let card {
      library.entries.append(card)
      index = LibraryIndex(entries: library.entries, now: now)
      if !studying { refresh() }
    }
  }

  func star(_ e: Entry) {
    guard practice == nil, let i = index[e.id] else { return }
    var x = library.entries[i]
    x["star"] = x.starred ? "0" : "1"
    do { try put(x) } catch { self.error = error.localizedDescription }
  }
  func renameBook(_ book: String, to input: String) throws {
    let name = input.clean
    guard !name.isEmpty, books.contains(book), !studying, !importingBook else {
      throw Problem(L("无法重命名这本词书。", "Unable to rename this book."))
    }
    guard name != book else { return }
    guard !books.contains(where: { $0 != book && $0.normal == name.normal }) else {
      throw Problem(L("已经有同名词书，请换一个名称。", "A book with this name already exists."))
    }
    func renamed(_ scope: Scope) -> Scope {
      guard scope.book == book else { return scope }
      if case .group(_, let group) = scope { return .group(name, group) }
      return .book(name)
    }
    var next = library
    for i in next.entries.indices where next.entries[i].book == book { next.entries[i].book = name }
    for i in next.reading.indices where next.reading[i].book == book {
      next.articles?[i].book = name
    }
    let prior = scope.map(renamed)
    let selected = selection
    let search = query
    try commit(next)
    scope = prior
    query = search
    if let selected, visible.contains(where: { $0.id == selected }) { selection = selected }
    if let old = location, old.scope.book == book {
      let updated = StudyLocation(
        scope: renamed(old.scope), query: old.query, filter: old.filter,
        id: old.id, notebookWord: old.notebookWord, active: old.active)
      location = updated
      studyDefaults?.set(try? JSONEncoder().encode(updated), forKey: "studyLocation")
    }
    guard let defaults = studyDefaults else { return }
    if defaults.string(forKey: "studyBook") == book { defaults.set(name, forKey: "studyBook") }
    var paths = defaults.dictionary(forKey: SourceLinks.key) as? [String: String] ?? [:]
    let previousFolder = paths.removeValue(forKey: book)
    paths[name] = previousFolder
    defaults.set(paths, forKey: SourceLinks.key)
    defaults.set(defaults.string(forKey: "reading.\(book)"), forKey: "reading.\(name)")
    defaults.removeObject(forKey: "reading.\(book)")
  }

  func removeBook(_ b: String) {
    do {
      try library.save(to: folder.appending(path: "BeforeRemoval-\(UUID()).json"))
      var lib = library
      lib.entries.removeAll { $0.book == b }
      lib.articles?.removeAll { $0.book == b }
      try commit(lib)
    } catch { self.error = error.localizedDescription }
  }
  func remove(_ e: Entry) {
    do {
      var lib = library
      lib.detachMarks(for: e)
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
  private func remember(active: Bool) {
    guard let entry = current else { return }
    let point = StudyLocation(
      scope: scope ?? .all, query: query, filter: scope == .notebook ? notebookFilter : 0,
      id: entry.id, notebookWord: practice == nil ? nil : entry.word.normal, active: active)
    location = point
    studyDefaults?.set(try? JSONEncoder().encode(point), forKey: "studyLocation")
  }

  private func studyEntries() -> [Entry] {
    if let practice { return practice.cards }
    if scope == .due {
      // Include future reviews in the pool so they can become due while we study.
      return index.matching(library.entries, scope: .all, query: query, now: now)
        .filter { $0.card != nil }
    }
    guard case .group(let book, let group) = scope, query.clean.isEmpty else { return visible }
    let bookEntries = index.matching(library.entries, scope: .book(book), query: "", now: now)
    guard let first = visible.first,
      let pivot = bookEntries.firstIndex(where: { $0.id == first.id })
    else { return visible }
    // New words start in the chosen chapter, then continue through this book.
    return visible + bookEntries[pivot...].filter { $0["group"] != group } + bookEntries[..<pivot]
  }

  func start() {
    guard canStart else { return }
    reading = nil
    clearArticleFilter()
    tick()
    if scope != .due { refresh() }
    if scope == .notebook {
      guard !marked.isEmpty else { return }
      practice = NotebookPractice(words: marked, entries: library.entries)
    } else {
      guard !visible.isEmpty else { return }
      practice = nil
    }
    var resume: UUID?
    if let location, location.scope == scope, location.query == query,
      scope != .notebook || location.filter == notebookFilter
    {
      if let practice {
        resume = practice.cards.first { $0.word.normal == location.notebookWord }?.id
      } else {
        resume = location.id
      }
    }
    if resume == nil, case .group = scope {
      resume =
        visible.filter { $0.due(now) }.min {
          ($0.card?.due ?? .distantFuture) < ($1.card?.due ?? .distantFuture)
        }?.id
    }
    guard
      let flow = StudyStream(
        entries: studyEntries(), now: now, dueOnly: scope == .due, resume: resume)
    else { return }
    if let book = scope?.book {
      studyDefaults?.set(book, forKey: "studyBook")
      if case .group(_, let g) = scope {
        studyDefaults?.set(g, forKey: "studyGroup")
      } else {
        studyDefaults?.removeObject(forKey: "studyGroup")
      }
    }
    stream = flow
    previous = nil
    revealed = false
    runID = UUID()
    studying = true
    remember(active: true)
  }

  func reveal() {
    guard studying, current != nil else { return }
    revealed = true
  }

  func hideAnswer() { revealed = false }

  func answer(_ grade: Rating, at date: Date = Date()) throws {
    guard studying, revealed, let stream, let entry = current else { return }
    // Early retries and extra practice must not inflate repetitions or move the due date.
    let scheduled = practice == nil && (entry.card == nil || entry.due(date))
    var updated = entry
    if scheduled {
      updated = try StudyPlan.review(entry, grade: grade, at: date)
      try put(updated)
    }
    previous = (stream, entry, scheduled)
    self.stream?.advance(after: updated, missed: grade == .again, now: date)
    revealed = false
    remember(active: true)
  }

  func undoAnswer() throws {
    guard studying, let previous else { return }
    if previous.scheduled {
      guard let i = index[previous.entry.id] else { return }
      // Preserve notes and bookmarks changed since the answer.
      var restored = library.entries[i]
      restored.card = previous.entry.card
      try put(restored)
    }
    stream = previous.stream
    self.previous = nil
    revealed = true
    remember(active: true)
  }

  @objc func collect(
    _ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
  ) {
    guard let s = board.string(forType: .string)?.clean, !s.isEmpty else { return }
    guard panel == nil else {
      error.pointee =
        L(
          "请先关闭 \(appDisplayName) 中打开的面板。", "Close the open panel in \(appDisplayName) first."
        ) as NSString
      return
    }
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
    panel = .create(Entry(book: "我的生词", data: ["word": s]))
  }
}
