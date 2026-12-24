import SwiftUI

var appDisplayName: String { L("空椅默录", "Silence Bench") }

@main
struct FolioApp: App {
  @StateObject private var store = Store()
  @StateObject private var updates = UpdateController()
  @AppStorage("appearance") var appearance = "system"
  var scheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
  var body: some Scene {
    Window(appDisplayName, id: "main") {
      Browser().environmentObject(store).environmentObject(updates)
        .frame(minWidth: 920, minHeight: 590)
        .onAppear {
          NSApp.servicesProvider = store
          updates.start(store)
        }
        .environment(\.locale, store.uiLocale).preferredColorScheme(scheme)
        .background(WindowAppearance())
        .toolbarBackground(.hidden, for: .windowToolbar)
        .ignoresSafeArea(.container, edges: .top)
    }
    .defaultSize(width: 1150, height: 740)
    .windowStyle(.hiddenTitleBar)
    .commands {
      SidebarCommands()
      CommandGroup(after: .appInfo) {
        Button(updates.phase.title, action: updates.perform)
          .disabled(updates.phase.busy || (updates.phase.actionable && !store.canRestart))
      }
      CommandGroup(replacing: .newItem) {
        Button(ShortcutAction.newWord.title) { store.new() }
          .keyboardShortcut(store.shortcuts[.newWord])
        Button(L("导入文章…", "Import Articles…")) { store.chooseArticles() }
          .disabled(store.importingBook || store.panel != nil)
        Button(L("导入独立词典…", "Import Dictionary…")) { store.addDictionary() }.disabled(
          store.indexing)
        Button(ShortcutAction.importBook.title) { store.choose() }
          .keyboardShortcut(store.shortcuts[.importBook]).disabled(store.importingBook)
        Button(ShortcutAction.catalog.title) { store.panel = .catalog }
          .keyboardShortcut(store.shortcuts[.catalog])
        Divider()
        Button(ShortcutAction.exportList.title) { store.export(backup: false) }
          .keyboardShortcut(store.shortcuts[.exportList])
        Button(L("备份所有词书与进度…", "Back Up Library and Progress…")) { store.export(backup: true) }
        Button(L("在访达中显示数据", "Show Data in Finder")) {
          NSWorkspace.shared.activateFileViewerSelecting([Library.file])
        }
      }
      CommandMenu(L("学习", "Study")) {
        Menu(L("切换词书", "Switch Book")) { BookOptions().environmentObject(store) }
        Button(L("学习进度…", "Study Progress…")) {
          if let book = store.progressBook { store.panel = .progress(book) }
        }.disabled(store.books.isEmpty || store.panel != nil)
        Button(ShortcutAction.library.title) { store.browse() }
          .keyboardShortcut(store.shortcuts[.library])
        Button(ShortcutAction.start.title) { store.start() }
          .keyboardShortcut(store.shortcuts[.start]).disabled(!store.canStart)
        Divider()
        Group {
          ForEach(ShortcutAction.word, id: \.self) { action in
            Button(action.title) { store.performWordAction(action) }
              .keyboardShortcut(store.shortcuts.menuKey(action))
              .disabled(!store.canPerformWordAction(action))
          }
          Button(L("删除单词…", "Delete Word…")) { store.removing = store.current }.keyboardShortcut(
            .delete
          ).disabled(
            store.studying || store.current == nil)
        }.disabled(store.selectedWord == nil || store.panel != nil)
      }
    }
    Settings {
      Preferences().environmentObject(store).environment(\.locale, store.uiLocale)
        .preferredColorScheme(scheme)
    }
  }
}

struct WindowAppearance: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView { Host() }
  func updateNSView(_ view: NSView, context: Context) {}
  final class Host: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      window?.titlebarAppearsTransparent = true
      window?.titlebarSeparatorStyle = .none
      window?.isMovableByWindowBackground = true
    }
  }
}

struct BookmarkControl: View {
  @EnvironmentObject var s: Store
  let entry: Entry
  var body: some View {
    let title = entry.starred ? L("取消收藏", "Remove Bookmark") : L("收藏单词", "Add Bookmark")
    Button {
      s.star(entry)
    } label: {
      Image(systemName: entry.starred ? "bookmark.fill" : "bookmark")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(entry.starred ? Color.indigo : Color.secondary)
        .symbolEffect(.bounce, value: entry.starred)
        .frame(width: 32, height: 32).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .help(title)
      .accessibilityLabel(title)
      .accessibilityIdentifier("folio.bookmark")
  }
}

struct Browser: View {
  @LocalState private var columns: NavigationSplitViewVisibility = .automatic
  @LocalState private var collapsedBook: String?
  @EnvironmentObject var s: Store

  var body: some View {
    Group {
      if let point = s.reading, let article = s.article(point.articleID) {
        NavigationSplitView(columnVisibility: $columns) {
          sidebar.navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 350)
        } detail: {
          Reader(article: article, collapsed: columns == .detailOnly)
        }
      } else if s.studying {
        Session().id(s.runID)
      } else {
        library
      }
    }
    .navigationTitle(appDisplayName)
    .onChange(of: s.scope?.book) { collapsedBook = nil }
    .sheet(item: $s.panel) { p in
      Group {
        switch p {
        case .progress(let book): BookProgressSheet(book: book)
        case .rename(let book): RenameBook(book: book)
        case .create(let e): NewWord(entry: e)
        case .load(let data): ImportView(data: data)
        case .catalog: Catalog()
        }
      }.environmentObject(s)
    }
    .alert(
      appDisplayName,
      isPresented: Binding(get: { s.error != nil }, set: { if !$0 { s.error = nil } })
    ) {
      Button(L("好", "OK"), role: .cancel) {}
    } message: {
      Text(s.error ?? "")
    }
    .alert(
      L(
        "将“\(s.removingNotebookWord?.word ?? "")”移出单词本？",
        "Remove “\(s.removingNotebookWord?.word ?? "")” from Notebook?"),
      isPresented: Binding(
        get: { s.removingNotebookWord != nil }, set: { if !$0 { s.removingNotebookWord = nil } }),
      presenting: s.removingNotebookWord
    ) { item in
      Button(L("移出单词本", "Remove"), role: .destructive) { s.removeNotebookWord(item) }
      Button(L("取消", "Cancel"), role: .cancel) {}
    } message: { _ in
      Text(
        L(
          "单词本里的原句、释义和笔记也会移除。词书和复习进度会保留。",
          "Saved passages, meanings and notebook notes will also be removed. Book entries and schedules will be kept."
        ))
    }
    .alert(
      L("删除“\(s.removing?.word ?? "")”？", "Delete “\(s.removing?.word ?? "")”?"),
      isPresented: Binding(get: { s.removing != nil }, set: { if !$0 { s.removing = nil } }),
      presenting: s.removing
    ) { e in
      Button(L("删除", "Delete"), role: .destructive) { s.remove(e) }
      Button(L("取消", "Cancel"), role: .cancel) {}
    } message: { _ in
      Text(
        L(
          "此词的学习进度也会删除。原始词书文件不受影响。",
          "This also deletes study progress for this entry. The original file stays unchanged."))
    }
    .alert(
      L("移除词书“\(s.removingBook ?? "")”？", "Remove “\(s.removingBook ?? "")”?"),
      isPresented: Binding(
        get: { s.removingBook != nil }, set: { if !$0 { s.removingBook = nil } }),
      presenting: s.removingBook
    ) { b in
      Button(L("移除词书", "Remove Book"), role: .destructive) { s.removeBook(b) }
      Button(L("取消", "Cancel"), role: .cancel) {}
    } message: { _ in
      Text(
        L("将先备份所有数据。原始词书文件不受影响。", "A backup will be made first. The original file stays unchanged.")
      )
    }
    .onChange(of: s.selection) { _, id in
      if let id { UserDefaults.standard.set(id.uuidString, forKey: "last") }
    }
    .task(id: s.nextDue) {
      guard let due = s.nextDue else { return }
      do {
        try await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
        try Task.checkCancellation()
        s.tick()
      } catch { /* A different due date replaced this task. */  }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in s.tick() }
    .dropDestination(for: URL.self) { urls, _ in
      guard let u = urls.first(where: { $0.pathExtension.lowercased() == "mdx" }) ?? urls.first
      else { return false }
      if urls.count > 1
        && !urls.allSatisfy({ ["mdx", "mdd"].contains($0.pathExtension.lowercased()) })
      {
        return false
      }
      s.load(u)
      return true
    }

  }
  var library: some View {
    NavigationSplitView(columnVisibility: $columns) {
      sidebar.navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 350)
    } content: {
      VStack(spacing: 0) {
        // With the sidebar collapsed this column owns the traffic lights and the sidebar toggle.
        ListHeading().padding(.top, columns == .doubleColumn ? 38 : 0)
        if s.scope == .notebook { NotebookList() } else { list }
      }.ignoresSafeArea(.container, edges: .top)
        .navigationSplitViewColumnWidth(min: 198, ideal: 246, max: 380)
    } detail: {
      VStack(spacing: 0) {
        DetailControls().padding(.top, columns == .detailOnly ? 38 : 0)
        Group {
          if s.scope == .notebook {
            NotebookDetail()
          } else if let e = s.current {
            ScrollViewReader { scroll in
              ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                  Page(e: e)
                  Divider()
                  ReferencePane(word: e.word, scroll: scroll)
                }.frame(maxWidth: 680, alignment: .leading)
                  .padding(.horizontal, 38).padding(.vertical, 18).frame(maxWidth: .infinity)
              }
            }.id(e.id)
          } else if s.library.entries.isEmpty {
            ContentUnavailableView {
              Label(L("开始收集单词", "Start your collection"), systemImage: "books.vertical")
            } description: {
              Text(L("导入自己的词书，或从内置词书开始。", "Import a book or choose a built-in collection."))
            } actions: {
              Button(L("导入独立词典…", "Import Dictionary…")) { s.addDictionary() }.disabled(s.indexing)
              Button(L("导入词书…", "Import Book…")) { s.choose() }.buttonStyle(.borderedProminent)
              Button(L("内置词书", "Built-in Books")) { s.panel = .catalog }
            }
          } else {
            ContentUnavailableView(
              s.scope == .due && s.query.clean.isEmpty
                ? L("暂时没有到期词", "No reviews due") : L("没有匹配的单词", "No matching words"),
              systemImage: s.scope == .due && s.query.clean.isEmpty
                ? "checkmark.circle" : "text.magnifyingglass")
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }.ignoresSafeArea(.container, edges: .top)
        .background(Color(nsColor: .textBackgroundColor))

    }
  }
  func row(_ scope: Scope, _ symbol: String, _ color: Color) -> some View {
    Label {
      Text(scope.title).lineLimit(1)
    } icon: {
      Image(systemName: symbol).foregroundStyle(color)
    }
    .badge(s.count(scope)).tag(scope).help(scope.title)
  }
  var sidebar: some View {
    VStack(spacing: 0) {
      Button {
        if s.studying { s.reading = nil } else { s.start() }
      } label: {
        Label(
          s.studying ? L("继续学习", "Resume") : L("开始学习", "Start Studying"), systemImage: "play.fill"
        )
        .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
      }
      .buttonStyle(PrimaryActionStyle())
      .disabled(!s.studying && !s.canStart)
      .help(
        s.scope == .notebook && s.marked.isEmpty
          ? L("给单词评星或调整筛选条件后即可练习", "Rate a word or change your filters to practise.")
          : ShortcutAction.start.title
      )
      .padding(.horizontal, 14).padding(.top, 52).padding(.bottom, 10)

      // A macOS sidebar list can draw through safe-area insets. Only this middle region scrolls.
      sources.frame(maxHeight: .infinity).clipped()
      Divider().padding(.horizontal, 14)
      sidebarTools
    }
    .ignoresSafeArea(.container, edges: .top)
  }

  // A hidden chapter remains the current scope. Only project it onto the
  // parent for List's selection so folding never resets a search or passage.
  private var sidebarSelection: Scope? {
    if let collapsedBook, s.scope?.book == collapsedBook { return .book(collapsedBook) }
    return s.scope
  }

  @ViewBuilder private func bookRow(_ book: String) -> some View {
    let scope = Scope.book(book)
    let progress = s.progress(book)
    let label = Label {
      VStack(alignment: .leading, spacing: 3) {
        Text(book).lineLimit(1)
        if progress.total > 0 {
          HStack(spacing: 7) {
            StudyTrack(progress: progress, height: 3)
            Text(progress.counts).font(.caption).monospacedDigit().foregroundStyle(.secondary)
              .fixedSize()
          }
        }
      }.padding(.vertical, 2)
    } icon: {
      Image(systemName: "book.closed.fill").foregroundStyle(.teal)
    }
    if s.groups[book]?.isEmpty == false {
      let expanded = s.scope?.book == book && collapsedBook != book
      let action = expanded ? L("收起分组", "Collapse chapters") : L("展开分组", "Expand chapters")
      let toggle = {
        if s.scope?.book != book {
          s.selectLibraryScope(scope)
        } else {
          collapsedBook = expanded ? book : nil
        }
      }
      let disclosure = Image(systemName: expanded ? "chevron.down" : "chevron.right")
        .font(.system(size: 10, weight: .semibold)).frame(width: 18, height: 30)
        .foregroundStyle(.secondary).contentShape(Rectangle())
      HStack(spacing: 4) {
        if sidebarSelection == scope {
          Button(action: toggle) {
            HStack(spacing: 4) {
              label
              disclosure
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(book + " · " + action)
            .accessibilityValue(progress.studiedLabel)
        } else {
          label
          Button(action: toggle) { disclosure }.buttonStyle(.plain).accessibilityLabel(action)
        }
      }.tag(scope).help(book + " · " + progress.studiedLabel + " · " + action)
    } else {
      label.tag(scope).help(progress.total > 0 ? book + " · " + progress.studiedLabel : book)
    }
  }

  private var sources: some View {
    List(
      selection: Binding<Scope?>(
        get: { sidebarSelection },
        set: {
          if let target = $0, target != sidebarSelection { s.selectLibraryScope(target) }
        })
    ) {
      Section(L("学习", "Study")) {
        row(.all, "square.stack.3d.up.fill", .blue)
        row(.due, "clock.arrow.circlepath", .green)
        row(.stars, "bookmark.fill", .indigo)
        row(.notebook, "star.fill", .orange)
        Button {
          if let book = s.progressBook { s.panel = .progress(book) }
        } label: {
          Label {
            Text(L("学习进度", "Study Progress"))
          } icon: {
            Image(systemName: "chart.bar.fill").foregroundStyle(accent)
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(s.books.isEmpty)
      }
      Section(L("我的词书", "My Books")) {
        ForEach(s.books, id: \.self) { b in
          bookRow(b)
            .contextMenu {
              Button(L("学习进度…", "Study Progress…")) { s.panel = .progress(b) }
              Button(L("阅读文章", "Read articles")) { s.showReader(b) }
              Button(L("导入文章…", "Import articles…")) { s.chooseArticles(b) }
              Button(L("学习这本词书", "Study This Book")) { s.openBook(b) }
              Button(L("重命名词书…", "Rename Book…")) { s.panel = .rename(b) }.disabled(s.importingBook)
              Divider()
              Button(L("移除词书…", "Remove Book…"), role: .destructive) { s.removingBook = b }
            }
          if let gs = s.groups[b], s.scope?.book == b, collapsedBook != b {
            ForEach(gs, id: \.self) { g in
              HStack(spacing: 8) {
                Image(systemName: "text.alignleft").font(.caption).foregroundStyle(.secondary)
                Text(g.replacingOccurrences(of: "　", with: " ")).lineLimit(1)
              }.padding(.leading, 10).tag(Scope.group(b, g)).help(g)
            }
          }
        }
      }
    }.listStyle(.sidebar)
  }

  private var sidebarTools: some View {
    VStack(alignment: .leading, spacing: 12) {
      Button {
        s.panel = .catalog
      } label: {
        Label(L("内置词书", "Built-in Books"), systemImage: "books.vertical")
      }.help(ShortcutAction.catalog.title)
      Button {
        s.choose()
      } label: {
        Label(
          s.importingBook ? L("正在读取…", "Reading…") : L("导入词书…", "Import Book…"),
          systemImage: "square.and.arrow.down")
      }.help(ShortcutAction.importBook.title).disabled(s.importingBook)
      Button {
        s.addDictionary()
      } label: {
        Label(
          s.indexing ? L("正在导入…", "Importing…") : L("导入词典…", "Import Dictionary…"),
          systemImage: "character.book.closed")
      }.disabled(s.indexing)
      SidebarSettings()
    }.buttonStyle(.plain)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 18).padding(.vertical, 14)
      .fixedSize(horizontal: false, vertical: true)
  }

  var list: some View {
    VStack(spacing: 0) {
      ScrollViewReader { proxy in
        List(s.visible, selection: $s.selection) { e in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(e.word).font(.system(size: 15, weight: .medium)).lineLimit(1)
              Spacer()
              if e.due(s.now) { Circle().fill(.green).frame(width: 7, height: 7) }
              if s.library.personalStars(e.word) > 0 {
                HStack(spacing: 2) {
                  Image(systemName: "star.fill")
                  Text(String(s.library.personalStars(e.word)))
                }.foregroundStyle(.orange).font(.caption)
              }
              if e.starred {
                Image(systemName: "bookmark.fill").foregroundStyle(.indigo).font(.caption)
              }
            }
            Text(e["meaning"].isEmpty ? e["definition"] : e["meaning"]).foregroundStyle(.secondary)
              .lineLimit(1).font(.system(size: 12))
          }.padding(.vertical, 7).tag(e.id).listRowSeparator(.hidden)
            .contextMenu {
              Button(e.starred ? L("取消收藏", "Remove Bookmark") : L("添加收藏", "Add Bookmark")) {
                s.star(e)
              }
              Button(L("朗读", "Listen")) { s.speak(e.word) }
              Button(L("删除…", "Delete…"), role: .destructive) { s.removing = e }
            }
        }.listStyle(.inset).scrollContentBackground(.hidden)
          .onAppear {
            if let id = s.selection {
              DispatchQueue.main.async { proxy.scrollTo(id) }
            }
          }
          .onChange(of: s.selection) { _, id in
            if let id { proxy.scrollTo(id) }
          }
      }
    }
  }
}

// Use the property wrapper on Command Line Tools without the SwiftUI macro plug-in.
typealias LocalState<T> = SwiftUI.State<T>
