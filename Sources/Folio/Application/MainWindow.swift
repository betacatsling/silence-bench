import SwiftUI

struct MainWindow: View {
  @EnvironmentObject private var store: Store
  @LocalState private var searching = false
  @LocalState private var sidebarHidden = false
  @LocalState private var disclosure = SidebarDisclosure()

  var body: some View {
    let tabs = !searching && store.hasReadingSource
    Group {
      if store.isShowingStudy {
        Session().id(store.runID)
      } else {
        LibrarySplit(hidden: $sidebarHidden) {
          LibrarySidebar(disclosure: $disclosure, searching: searching)
        } detail: {
          Reader(
            article: store.reading.flatMap { store.article($0.articleID) },
            sidebarHidden: sidebarHidden, showsTabs: tabs
          ) {
            VStack(spacing: 0) {
              ListHeading(showsTabs: tabs, searching: $searching)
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
