import SwiftUI

struct MainWindow: View {
  @EnvironmentObject private var store: Store
  @Environment(\.accessibilityReduceMotion) private var reduced
  @LocalState private var searching = false
  @LocalState private var showsDetail = true
  @LocalState private var fullScreen = false
  @LocalState private var sidebarHidden = false
  @LocalState private var sidebarWidth: CGFloat = 222
  @LocalState private var coveredRun: UUID?
  @LocalState private var disclosure = SidebarDisclosure()

  var body: some View {
    let tabs = !searching && store.hasReadingSource
    let studying = store.isShowingStudy
    let run = studying ? store.runID : nil
    let phase: LibraryPhase =
      if !studying { .visible } else if reduced || run == coveredRun { .covered } else { .covering }
    ZStack {
      // Keep the split in place. Reader releases the covered documents once
      // the incoming paper has finished using their last rendered frames.
      LibrarySplit(
        hidden: $sidebarHidden, width: $sidebarWidth, active: !studying, fullScreen: fullScreen
      ) {
        LibrarySidebar(disclosure: $disclosure, searching: searching)
      } detail: {
        Reader(
          article: store.reading.flatMap { store.article($0.articleID) },
          sidebarHidden: sidebarHidden, showsTabs: tabs, inspector: $showsDetail
        ) {
          VStack(spacing: 0) {
            ListHeading(showsTabs: tabs, searching: $searching, showsDetail: $showsDetail)
            if store.scope == .notebook {
              NotebookList()
            } else {
              VocabularyList(entries: store.visible)
            }
          }
        } detail: {
          LibraryDetail()
        }
      }
      .environment(\.libraryPhase, phase)
      .transaction { $0.animation = nil }
      .allowsHitTesting(!studying)
      .accessibilityHidden(studying)
      StudySurface(
        session: studying
          ? store.current.map {
            Session(entry: $0, position: store.position, revealed: store.revealed)
          }
          : nil,
        run: run, sidebar: sidebarHidden ? nil : sidebarWidth
      ) { id in
        if store.isShowingStudy, store.runID == id { coveredRun = id }
      }
      .allowsHitTesting(studying)
      .accessibilityHidden(!studying)
    }
    .onChange(of: studying) { if !studying { coveredRun = nil } }
    .navigationTitle(appDisplayName)
    .onChange(of: store.scope, initial: true) { previous, current in
      disclosure.update(from: previous, to: current)
    }
    .onChange(of: store.showingNewWord) { if store.showingNewWord { showsDetail = true } }
    .modifier(WindowDialogs())
    .task(id: store.nextDue) {
      guard let due = store.nextDue else { return }
      do {
        try await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
        try Task.checkCancellation()
        store.tick()
      } catch { /* A different due date replaced this task. */  }
    }
    .background(WindowAppearance(fullScreen: $fullScreen))
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    {
      _ in store.tick()
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let source = Self.importSource(for: urls) else { return false }
      store.load(source)
      return true
    }
  }

  /// A dictionary and its companion archives are one import. Never silently discard
  /// unrelated documents in a multi-file drop.
  nonisolated static func importSource(for urls: [URL]) -> URL? {
    if urls.count == 1 { return urls.first }
    let dictionaries = urls.filter { $0.pathExtension.lowercased() == "mdx" }
    guard dictionaries.count <= 1, let source = dictionaries.first ?? urls.first else { return nil }
    let folder = source.deletingLastPathComponent().standardizedFileURL
    let stem = source.deletingPathExtension().lastPathComponent
    let base =
      dictionaries.isEmpty
      ? stem.replacingOccurrences(of: #"\.\d+$"#, with: "", options: .regularExpression) : stem
    let pattern = "^" + NSRegularExpression.escapedPattern(for: base) + #"(?:\.\d+)?\.mdd$"#
    guard
      urls.allSatisfy({ url in
        url == dictionaries.first
          || (url.deletingLastPathComponent().standardizedFileURL == folder
            && url.lastPathComponent.range(
              of: pattern, options: [.regularExpression, .caseInsensitive]) != nil)
      })
    else { return nil }
    return source
  }
}
