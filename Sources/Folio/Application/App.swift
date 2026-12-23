import SwiftUI

@main
struct FolioApp: App {
  @StateObject private var store = Store()
  @StateObject private var updates = UpdateController()
  @AppStorage("appearance") var appearance = "system"
  var scheme: ColorScheme? { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
  var body: some Scene {
    Window("词页", id: "main") {
      Browser().environmentObject(store).environmentObject(updates)
        .frame(minWidth: 920, minHeight: 590)
        .onAppear { NSApp.servicesProvider = store; updates.start(store) }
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
        Button(L("新建单词", "New Word")) { store.new() }.keyboardShortcut("n")
        Button(L("导入独立词典…", "Import Dictionary…")) { store.addDictionary() }.disabled(
          store.indexing)
        Button(L("导入词书…", "Import Book…")) { store.choose() }.keyboardShortcut("i").disabled(
          store.importingBook)
        Button(L("浏览内置词书…", "Browse Built-in Books…")) { store.panel = .catalog }.keyboardShortcut(
          "b", modifiers: [.command, .shift])
        Divider()
        Button(L("导出当前列表为 CSV…", "Export List as CSV…")) { store.export(backup: false) }
          .keyboardShortcut(
            "e", modifiers: [.shift, .command])
        Button(L("备份所有词书与进度…", "Back Up Library and Progress…")) { store.export(backup: true) }
        Button(L("在访达中显示数据", "Show Data in Finder")) {
          NSWorkspace.shared.activateFileViewerSelecting([Library.file])
        }
      }
      CommandMenu(L("学习", "Study")) {
        Menu(L("切换词书", "Switch Book")) { BookOptions().environmentObject(store) }
        Button(L("词书与词条", "Library")) { store.browse() }.keyboardShortcut("l")
        Button(L("开始学习", "Start Studying")) { store.start() }.keyboardShortcut(.return).disabled(
          store.scope == .notebook)
        Divider()
        Group {
          Button(L("朗读单词", "Read Word")) { if let e = store.current { store.speak(e.word) } }
            .keyboardShortcut("r")
          Button(L("朗读例句", "Read Example")) {
            if let e = store.current { store.speak(e["example"]) }
          }
          .keyboardShortcut("r", modifiers: [.command, .shift])
          Button(L("切换收藏", "Toggle Bookmark")) { if let e = store.current { store.star(e) } }
            .keyboardShortcut("d")
          Button(L("删除单词…", "Delete Word…")) { store.removing = store.current }.keyboardShortcut(
            .delete
          ).disabled(
            store.studying)
        }.disabled(store.current == nil || store.panel != nil)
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
    }.buttonStyle(.plain).help(title + " ⌘D").accessibilityLabel(title)
      .accessibilityIdentifier("folio.bookmark")
  }
}

struct Browser: View {
  @LocalState private var columns: NavigationSplitViewVisibility = .automatic
  @EnvironmentObject var s: Store

  var body: some View {
    Group {
      if s.studying { Session().id(s.runID) } else { library }
    }
    .navigationTitle("")
    .sheet(item: $s.panel) { p in
      Group {
        switch p {
        case .create(let e): NewWord(entry: e)
        case .load(let data): ImportView(data: data)
        case .catalog: Catalog()
        }
      }.environmentObject(s)
    }
    .alert("词页", isPresented: Binding(get: { s.error != nil }, set: { if !$0 { s.error = nil } })) {
      Button(L("好", "OK"), role: .cancel) {}
    } message: {
      Text(s.error ?? "")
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
            ScrollView {
              VStack(alignment: .leading, spacing: 24) {
                Page(e: e)
                Divider()
                ReferencePane(word: e.word)
              }.frame(maxWidth: 680, alignment: .leading)
                .padding(.horizontal, 38).padding(.vertical, 18).frame(maxWidth: .infinity)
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
              s.scope == .due ? L("暂时没有到期词", "No reviews due") : L("没有匹配的单词", "No matching words"),
              systemImage: s.scope == .due ? "checkmark.circle" : "text.magnifyingglass")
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
    List(selection: $s.scope) {
      Section(L("学习", "Study")) {
        row(.all, "square.stack.3d.up.fill", .blue)
        row(.due, "clock.arrow.circlepath", .green)
        row(.stars, "bookmark.fill", .indigo)
        row(.notebook, "star.fill", .orange)
      }
      Section(L("我的词书", "My Books")) {
        ForEach(s.books, id: \.self) { b in
          row(.book(b), "book.closed.fill", .teal)
            .contextMenu {
              Button(L("学习这本词书", "Study This Book")) { s.openBook(b) }
              Button(L("移除词书…", "Remove Book…"), role: .destructive) { s.removingBook = b }
            }
          if let gs = s.groups[b], s.scope?.book == b {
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
      .safeAreaInset(edge: .top) {
        Color.clear.frame(height: 34)

        if s.scope != .notebook {
          Button {
            s.start()
          } label: {
            Label(L("开始学习", "Start Studying"), systemImage: "play.fill").frame(
              maxWidth: .infinity, minHeight: 36
            ).font(
              .headline)
          }.buttonStyle(PrimaryActionStyle())
            .disabled(s.visible.isEmpty).padding(.horizontal, 14).padding(.vertical, 10)
        }
      }
      .safeAreaInset(edge: .bottom) {
        VStack(alignment: .leading, spacing: 12) {

          Button {
            s.panel = .catalog
          } label: {
            Label(L("内置词书", "Built-in Books"), systemImage: "books.vertical")
          }
          Button {
            s.choose()
          } label: {
            Label(
              s.importingBook ? L("正在读取…", "Reading…") : L("导入词书…", "Import Book…"),
              systemImage: "square.and.arrow.down")
          }
          Button {
            s.addDictionary()
          } label: {
            Label(
              s.indexing ? L("正在导入…", "Importing…") : L("导入词典…", "Import Dictionary…"),
              systemImage: "character.book.closed")
          }.disabled(s.indexing)
          SettingsLink { Label(L("设置", "Settings"), systemImage: "gearshape") }
          UpdateButton().padding(.top, -6)
        }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading).padding(18).padding(.bottom, -8)
      }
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
