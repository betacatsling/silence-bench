import SwiftUI

struct MainWindow: View {
  @EnvironmentObject private var store: Store
  @LocalState private var searching = false
  @LocalState private var sidebarHidden = false
  @LocalState private var disclosure = SidebarDisclosure()

  private var showsTabs: Bool {
    guard !searching, store.query.isEmpty, let book = store.scope.book else { return false }
    return store.hasArticles(in: book)
      || store.visible.contains { !$0[Entry.sourcePathKey].isEmpty }
  }

  var body: some View {
    let tabs = showsTabs
    Group {
      if store.isShowingStudy {
        Session().id(store.runID)
      } else {
        LibrarySplit(hidden: $sidebarHidden) {
          LibrarySidebar(disclosure: $disclosure, sidebarHidden: $sidebarHidden)
        } detail: {
          Reader(
            article: store.reading.flatMap { store.article($0.articleID) },
            sidebarHidden: $sidebarHidden, showsTabs: tabs
          ) {
            VStack(spacing: 0) {
              ListHeading(
                expandedBook: disclosure.expandedBook, sidebarHidden: sidebarHidden,
                showsTabs: tabs, searching: $searching)
              if store.scope == .notebook { NotebookList() } else { VocabularyList() }
            }
          } detail: {
            LibraryDetail()
          }
        }
      }
    }
    .navigationTitle(appDisplayName)
    .onChange(of: store.scope, initial: true) { previous, current in
      disclosure.update(from: previous, to: current)
    }
    .modifier(WindowDialogs())
    .task(id: store.nextDue) {
      guard let due = store.nextDue else { return }
      do {
        try await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
        try Task.checkCancellation()
        store.tick()
      } catch { /* A different due date replaced this task. */  }
    }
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
    guard urls.allSatisfy({ ["mdx", "mdd"].contains($0.pathExtension.lowercased()) })
    else { return nil }
    return urls.first { $0.pathExtension.lowercased() == "mdx" } ?? urls.first
  }
}
