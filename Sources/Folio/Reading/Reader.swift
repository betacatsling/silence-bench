import SwiftUI

struct Reader<Words: View, Detail: View>: View {
  @EnvironmentObject var s: Store
  let article: ReadingArticle?
  // Retain the last location only while browsing that article's vocabulary.
  // Resolve its ID in the current library so edits and removals stay visible.
  @LocalState private var previous: ReadingPoint?
  private var displayed: ReadingArticle? {
    if let article { return article }
    guard let id = s.vocabularyArticle, previous?.articleID == id else { return nil }
    return s.article(id)
  }
  @Binding var sidebarHidden: Bool
  @ViewBuilder let words: Words
  @ViewBuilder let detail: Detail
  @LocalState private var query = ""
  @LocalState private var directoryOpen = false
  @LocalState private var inspector = true
  @LocalState private var picked: ReadingMark?
  @LocalState private var pickedArticle: UUID?
  @FocusState private var focused: Bool
  @LocalState private var jump: ReadingJump?
  @AppStorage("readingFont") private var size = 20.0

  private var selected: ReadingMark? {
    guard let article = displayed else { return nil }
    if let picked, pickedArticle == article.id { return picked }
    let active = s.reading ?? previous
    return article.marks.first { $0.id == active?.markID } ?? article.marks.first
  }

  var body: some View {
    let mark = selected
    ReadingSplit(reading: article != nil, inspecting: inspector && mark != nil) {
      if !s.studying { words }
    } detail: {
      if !s.studying { detail }
    } text: {
      if let displayed {
        VStack(spacing: 0) {
          controls(displayed)
          ReadingText(article: displayed, active: mark?.id, jump: jump, size: size, choose: select)
        }
      }
    } inspector: {
      if let displayed, inspector, let mark {
        WordInspector(
          article: displayed, mark: mark,
          goBack: { jump = ReadingJump(range: mark.range) }, finish: { picked = nil }
        ).id(mark.id)
      }
    }
    .ignoresSafeArea(.container, edges: .top)
    .onChange(of: s.reading, initial: true) { _, point in
      if let point { previous = point }
    }
    .onChange(of: article?.id, initial: true) { _, _ in focusArticle() }
  }

  private func focusArticle() {
    picked = nil
    jump = nil
    guard let article else {
      inspector = true
      directoryOpen = false
      query = ""
      return
    }
    UserDefaults.standard.set(article.id.uuidString, forKey: "reading.\(article.book)")
    if let id = s.reading?.markID, let mark = article.marks.first(where: { $0.id == id }) {
      jump = ReadingJump(range: mark.range)
      inspector = true
    } else if let range = s.reading?.selection {
      select(range)
      jump = ReadingJump(range: range)
    }
  }

  private func select(_ range: NSRange) {
    guard let article else { return }
    inspector = true
    let matches = article.marks.filter { $0.range == range }
    if let first = matches.first {
      let hit =
        matches.firstIndex { $0.id == selected?.id }.map { matches[($0 + 1) % matches.count] }
        ?? first
      picked = nil
      s.reading = ReadingPoint(articleID: article.id, markID: hit.id)
    } else {
      pickedArticle = article.id
      picked = ReadingMark(range: range, word: article.string(range))
    }
  }

  private func controls(_ article: ReadingArticle) -> some View {
    HStack(spacing: 5) {
      if sidebarHidden {
        SidebarToggle(hidden: $sidebarHidden).padding(.leading, 76)
      }
      IconAction(symbol: "books.vertical", title: L("文章目录", "Articles")) {
        directoryOpen = true
      }.controlSurface()
        .popover(isPresented: $directoryOpen, arrowEdge: .bottom) {
          directory(article).frame(width: 290, height: 420)
        }
        .background(
          Button("") { directoryOpen = true }.keyboardShortcut(
            s.reading == nil ? nil : s.shortcuts[.search]
          ).opacity(0))
      Spacer(minLength: 0)
      ReadingTabs(reading: true) {
        s.showVocabulary(article, selected: selected?.entryID)
      }
      Spacer(minLength: 0)
      ToolGroup {
        Menu {
          Button(L("放大字号", "Larger text")) { size = min(30, size + 1) }.disabled(size >= 30)
          Button(L("缩小字号", "Smaller text")) { size = max(15, size - 1) }.disabled(size <= 15)
          Button(L("默认字号", "Default size")) { size = 20 }
          let sections = article.styles.filter { $0.kind == .heading }
          if !sections.isEmpty {
            Divider()
            Section(L("跳到场景", "Go to section")) {
              ForEach(sections, id: \.range.location) { section in
                Button(article.string(section.range)) {
                  jump = ReadingJump(range: section.range)
                }
              }
            }
          }
        } label: {
          Image(systemName: "textformat.size").controlIcon()
        }.controlMenu(L("字号与场景", "Text size and sections"))
        IconAction(symbol: "sidebar.right", title: L("显示或隐藏释义", "Toggle definitions")) {
          inspector.toggle()
        }
        .foregroundStyle(inspector && selected != nil ? accent : Color.primary)
        .disabled(selected == nil)
      }
    }.controlBar()
  }

  private func directory(_ article: ReadingArticle) -> some View {
    let all = s.library.reading.filter { $0.book == article.book }
    let results =
      query.clean.isEmpty
      ? all
      : all.filter {
        $0.title.localizedCaseInsensitiveContains(query.clean)
          || $0.source.localizedCaseInsensitiveContains(query.clean)
      }
    return VStack(alignment: .leading, spacing: 0) {
      SearchControl(
        prompt: L("搜索篇名或出处", "Title or source"), query: $query,
        focused: $focused, clear: { query = "" }, close: { directoryOpen = false }
      )
      .padding(12)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(results) { a in
              Button {
                directoryOpen = false
                if a.id != article.id { s.chooseReadingArticle(a) }
              } label: {
                ArticleRow(article: a).padding(.horizontal, 9)
                  .background(
                    a.id == article.id ? accent.opacity(0.10) : Color.clear,
                    in: .rect(cornerRadius: 8)
                  )
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).id(a.id)
            }
          }.padding(.horizontal, 8)
        }.onAppear { proxy.scrollTo(article.id) }
      }
      Divider().padding(.horizontal, 14)
      HStack {
        Button {
          directoryOpen = false
          s.chooseArticles(article.book)
        } label: {
          Label(L("导入文章…", "Import articles…"), systemImage: "square.and.arrow.down")
        }
        Spacer()
        if s.importingBook {
          ProgressView().controlSize(.small)
        } else if s.library.entries.contains(where: {
          $0.book == article.book && !$0["原文路径"].isEmpty
        }) {
          Button {
            directoryOpen = false
            s.linkSources(article.book)
          } label: {
            Image(systemName: "link.badge.plus").frame(width: 26, height: 24)
          }.help(L("载入尚未导入的原文", "Import missing sources"))
        }
      }.buttonStyle(ToolActionStyle()).disabled(s.importingBook)
        .padding(.horizontal, 12).frame(height: 34).controlSurface(interactive: false).padding(10)
    }.onDisappear { query = "" }
  }
}

struct ReadingTabs: View {
  let reading: Bool
  let switchMode: () -> Void

  private func tab(_ title: String, active: Bool) -> some View {
    Button {
      if !active { switchMode() }
    } label: {
      Text(title).font(.system(size: 13, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? accent : .secondary)
        .padding(.horizontal, 10).frame(height: ControlMetrics.height - 6)
        .background(active ? accent.opacity(0.11) : Color.clear, in: Capsule())
        .contentShape(Capsule())
    }.buttonStyle(ToolActionStyle()).accessibilityAddTraits(active ? .isSelected : [])
  }
  var body: some View {
    HStack(spacing: 0) {
      tab(L("阅读", "Read"), active: reading)
      tab(L("词汇", "Words"), active: !reading)
    }.padding(3).controlSurface(interactive: false).fixedSize()
  }
}

private struct ArticleRow: View {
  let article: ReadingArticle
  var body: some View {
    HStack(spacing: 10) {
      Group {
        if let data = article.styles.first(where: { $0.kind == .image })?.image,
          let image = NSImage(data: data)
        {
          Image(nsImage: image).resizable().scaledToFit()
        } else {
          Image(systemName: "doc.text").foregroundStyle(.secondary)
        }
      }.frame(width: 28, height: 31)
      VStack(alignment: .leading, spacing: 3) {
        Text(article.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
        if article.source != article.title {
          Text(
            article.source.hasSuffix(" · " + article.title)
              ? String(article.source.dropLast(article.title.count + 3)) : article.source
          )
          .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
      Text("\(article.marks.count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }.padding(.vertical, 5).help(article.source)
  }
}
