import Combine
import FSRS
import Foundation

/// Reading may temporarily cover a session. The reader never owns or mutates its cursor.
private enum Destination {
  case library
  case reader(ReadingPoint, returningTo: StudySession?)
  case study(StudySession)

  var session: StudySession? {
    switch self {
    case .library: nil
    case .reader(_, let session): session
    case .study(let session): session
    }
  }
}

/// Main-window coordinator. Views send navigation intents here. Business rules live
/// in StudySession and LibraryBrowser, with all persisted mutations in LibraryRepository.
@MainActor
final class Store: NSObject, ObservableObject {
  let repository: LibraryRepository
  let settings: AppSettings
  let history: StudyHistory
  let voicePlayer = VoicePlayer()

  @Published private var destination = Destination.library
  @Published private var browser = LibraryBrowser() {
    didSet {
      if let id = browser.selection, id != oldValue.selection { history.rememberSelection(id) }
    }
  }

  @Published var newWordDraft: WordDraft?
  @Published var showingNewWord = false
  @Published var wordEdits: [UUID: WordDraft] = [:]
  @Published var panel: Panel?
  @Published var error: String?
  @Published var pendingRemoval: Removal?
  @Published var indexing = false
  @Published var importingBook = false

  override convenience init() { self.init(folder: Library.folder, studyDefaults: .standard) }
  init(folder: URL, studyDefaults: UserDefaults? = nil) {
    repository = LibraryRepository(folder: folder)
    settings = AppSettings(defaults: studyDefaults ?? .standard, folder: folder)
    history = StudyHistory(defaults: studyDefaults)
    super.init()
    if let failure = repository.loadError {
      error =
        L("无法读取词库，已停止写入。", "Unable to read the library. Changes are disabled. ")
        + failure.localizedDescription
      return
    }
    let resume = history.restore(&browser, in: repository)
    if resume && canStart { start() } else { showArticleOnlyBookIfNeeded() }
  }

  var studyDefaults: UserDefaults? { history.defaults }
  var library: Library { repository.library }
  var books: [String] { repository.books }
  var groups: [String: [String]] { repository.index.groups }
  var now: Date { repository.now }
  var nextDue: Date? { repository.index.nextDue }
  func entry(_ id: UUID) -> Entry? { repository.entry(id) }
  func article(_ id: UUID) -> ReadingArticle? { repository.article(id) }
  func count(_ scope: Scope) -> Int { repository.count(scope) }
  func bookCounts(_ book: String) -> BookCounts { repository.index.bookCounts(book) }

  var scope: Scope { browser.scope }
  var vocabularyArticle: UUID? { browser.articleID }
  var vocabularyPoint: ReadingPoint? { browser.articlePoint }
  var hasReadingSource: Bool { browser.hasReadingSource }
  var visible: [Entry] { browser.visible }
  var marked: [NotebookWord] { browser.marked }
  var query: String {
    get { browser.query }
    set {
      guard !studying, newValue != query else { return }
      browser.search(newValue, in: repository)
    }
  }
  var selection: UUID? {
    get { browser.selection }
    set {
      guard !studying, reading == nil, newValue != selection else { return }
      if let id = newValue, !visible.contains(where: { $0.id == id }) { return }
      browser.selection = newValue
    }
  }
  var notebookSelection: String? {
    get { showingNewWord && scope == .notebook ? nil : browser.notebookSelection }
    set {
      guard scope == .notebook, reading == nil, notebookSelection != newValue else { return }
      if let id = newValue, !marked.contains(where: { $0.id == id }) { return }
      showingNewWord = false
      browser.notebookSelection = newValue
    }
  }
  var notebookFilter: Int {
    get { browser.notebookFilter }
    set {
      if scope == .notebook, newValue != notebookFilter {
        browser.filterNotebook(newValue, in: repository)
      }
    }
  }

  var reading: ReadingPoint? {
    if case .reader(let point, _) = destination { return point }
    return nil
  }
  var isShowingStudy: Bool {
    if case .study = destination { return true }
    return false
  }
  var studying: Bool { destination.session != nil }
  var current: Entry? { (destination.session?.currentID ?? selection).flatMap(repository.entry) }
  var runID: UUID? { destination.session?.id }
  var position: Int { destination.session?.position ?? 0 }
  var revealed: Bool { destination.session?.revealed == true }
  var canUndoAnswer: Bool { destination.session?.canUndo == true }
  var canStart: Bool {
    scope.book != nil && !studying && panel == nil && !importingBook && !visible.isEmpty
  }
  var canResumeOrStart: Bool { studying ? reading != nil && panel == nil : canStart }

  func resumeOrStart() {
    guard canResumeOrStart else { return }
    if case .reader(_, let session?) = destination {
      destination = .study(session)
    } else {
      start()
    }
  }

  func start() {
    guard canStart, let book = scope.book else { return }
    repository.advance(to: Date())
    guard
      let session = StudySession(
        source: browser.source, visible: visible, wholeBook: repository.matching(.book(book)),
        resume: history.location, now: now)
    else { return }
    history.remember(session, active: true, starting: true)
    browser.beginStudy()
    destination = .study(session)
  }

  func openBook(_ book: String, group: String? = nil) {
    browse()
    browser.select(group.map { .group(book, $0) } ?? .book(book), in: repository)
    query = ""
    if !showArticleOnlyBookIfNeeded() { start() }
  }

  func reveal() {
    guard case .study(var session) = destination, !session.revealed else { return }
    session.reveal()
    destination = .study(session)
  }

  func hideAnswer() {
    guard case .study(var session) = destination, session.revealed else { return }
    session.hide()
    destination = .study(session)
  }

  func answer(_ grade: Rating, at date: Date = Date()) throws {
    guard case .study(var session) = destination, session.revealed, let entry = current else {
      return
    }
    try session.answer(grade, entry: entry, at: date, save: put)
    destination = .study(session)
    history.remember(session, active: true)
  }

  func undoAnswer() throws {
    guard case .study(var session) = destination, session.canUndo else { return }
    try session.undo(entry: entry, save: put)
    destination = .study(session)
    history.remember(session, active: true)
  }

  func browse() {
    if let session = destination.session {
      history.remember(session, active: false)
      browser.selection = session.currentID
      refreshBrowser()
    }
    destination = .library
  }

  func openReading(_ point: ReadingPoint) {
    guard let article = article(point.articleID) else { return }
    if let range = point.selection, !article.contains(range) { return }
    if reading?.articleID != point.articleID { history.rememberArticle(article) }
    destination = .reader(point, returningTo: destination.session)
  }

  func selectReadingScope(_ target: Scope) {
    guard !studying, scope != target else { return }
    browser.select(target, in: repository)
  }

  func showVocabulary(_ article: ReadingArticle, selected: UUID?) {
    guard let current = self.article(article.id) else { return }
    let point = reading
    browse()
    browser.showVocabulary(current, selected: selected, from: point, in: repository)
  }

  func clearArticleFilter() {
    guard !studying, vocabularyArticle != nil else { return }
    browser.clearArticle(in: repository)
  }

  func selectLibraryScope(_ target: Scope) {
    let wasReading = reading != nil
    browse()
    browser.select(target, in: repository)
    if showArticleOnlyBookIfNeeded() { return }
    if wasReading, let book = target.book, let first = current,
      let point = origins(first).first, article(point.articleID)?.book == book
    {
      openReading(point)
    }
  }

  @discardableResult
  private func showArticleOnlyBookIfNeeded() -> Bool {
    guard case .book(let book) = scope, count(scope) == 0, hasArticles(in: book) else {
      return false
    }
    showReader(book)
    return true
  }

  func selectSavedEntry(_ entry: Entry) {
    browse()
    if !visible.contains(where: { $0.id == entry.id }) {
      browser.select(.book(entry.book), in: repository)
      query = ""
    }
    selection = entry.id
  }

  func resetStudyHistory() {
    history.reset()
    destination = .library
    browser = LibraryBrowser()
    refreshBrowser()
  }

  func filteredEntries() -> [Entry] {
    repository.matching(browser.scope, query: query, articleID: vocabularyArticle)
  }

  func tick() {
    repository.advance(to: Date())
    if scope == .due { refreshBrowser() } else { objectWillChange.send() }
  }

  func refreshBrowser() { browser.refresh(in: repository) }

  func commit(_ next: Library, renamed: Scope? = nil) throws {
    try repository.replace(with: next)
    wordEdits = wordEdits.filter { entry($0.key) != nil }
    reconcile(renamed: renamed)
  }

  func put(_ entry: Entry) throws {
    try put(entry, notebookChanges: [])
  }

  func put(_ entry: Entry, notebookChanges: [NotebookWord]) throws {
    switch try repository.put(entry, notebookChanges: notebookChanges) {
    case .structure: reconcile()
    case .entry:
      if studying { objectWillChange.send() } else { refreshBrowser() }
    }
  }

  private func reconcile(renamed: Scope? = nil) {
    if let session = destination.session {
      history.remember(session, active: false)
      destination = .library
      browser.selection = session.currentID
    }
    if let point = reading, article(point.articleID) == nil { destination = .library }
    browser.reconcile(in: repository, renamed: renamed)
  }
}
