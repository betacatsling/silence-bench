import SwiftUI

struct MainWindow: View {
  @EnvironmentObject private var store: Store
  @LocalState private var sidebarHidden = false
  @LocalState private var disclosure = SidebarDisclosure()

  private var columns: Binding<NavigationSplitViewVisibility> {
    Binding(
      get: { sidebarHidden ? .detailOnly : .all },
      set: { sidebarHidden = $0 == .detailOnly || $0 == .doubleColumn }
    )
  }

  var body: some View {
    Group {
      if store.isShowingStudy {
        Session().id(store.runID)
      } else {
        NavigationSplitView(columnVisibility: columns) {
          LibrarySidebar(disclosure: $disclosure, sidebarHidden: $sidebarHidden)
            .navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 350)
        } detail: {
          Reader(
            article: store.reading.flatMap { store.article($0.articleID) },
            sidebarHidden: $sidebarHidden
          ) {
            VStack(spacing: 0) {
              if sidebarHidden { SidebarToggle(hidden: $sidebarHidden).bar() }
              ListHeading(expandedBook: disclosure.expandedBook)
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
