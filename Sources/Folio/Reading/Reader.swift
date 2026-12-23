import SwiftUI

struct Reader: View {
  @EnvironmentObject var s: Store
  let article: ReadingArticle
  @LocalState private var query = ""
  let collapsed: Bool
  @LocalState private var directoryOpen = false
  @LocalState private var inspector = true
  @LocalState private var picked: ReadingMark?
  @LocalState private var pickedArticle: UUID?
  @FocusState private var focused: Bool
  @LocalState private var jump: ReadingJump?
  @AppStorage("readingFont") private var size = 20.0

  private var articles: [ReadingArticle] {
    s.library.reading.filter { $0.book == article.book }
  }

  private var selected: ReadingMark? {
    if let picked, pickedArticle == article.id { return picked }
    return article.marks.first { $0.id == s.reading?.markID } ?? article.marks.first
  }

  var body: some View {
    GeometryReader { geo in
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          controls.padding(.top, collapsed ? 38 : 0)
          ReadingText(
            article: article, active: selected?.id, jump: jump, size: size, choose: select
          )

        }.frame(maxWidth: .infinity)
        if inspector, let selected {
          Divider()
          WordInspector(
            article: article, mark: selected,
            goBack: {
              jump = ReadingJump(range: selected.range)
            }, finish: { picked = nil }
          )
          .id(selected.id)
          .frame(width: min(465, max(310, geo.size.width * 0.40)))
        }
      }
    }.ignoresSafeArea(.container, edges: .top)
      .background(Color(nsColor: .textBackgroundColor))
      .onAppear { focusArticle() }
      .onChange(of: article.id) { focusArticle() }
  }

  private func focusArticle() {
    picked = nil
    jump = nil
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

  private var controls: some View {
    HStack(spacing: 5) {
      IconAction(symbol: "books.vertical", title: L("文章目录", "Articles")) {
        directoryOpen = true
      }.controlSurface()
        .popover(isPresented: $directoryOpen, arrowEdge: .bottom) {
          directory.frame(width: 290, height: 420)
        }
        .background(
          Button("") { directoryOpen = true }.keyboardShortcut(s.shortcuts[.search]).opacity(0))
      Spacer(minLength: 0)
      ReadingTabs(reading: true) {
        s.showVocabulary(article, selected: selected?.entryID)
      }
      Spacer(minLength: 0)
      HStack(spacing: 1) {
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
          Image(systemName: "textformat.size").font(.system(size: 15, weight: .medium)).frame(
            width: 34, height: 34)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
          .help(L("字号与场景", "Text size and sections"))
        IconAction(symbol: "sidebar.right", title: L("显示或隐藏释义", "Toggle definitions")) {
          inspector.toggle()
        }
        .disabled(selected == nil)
      }.padding(.horizontal, 3).controlSurface()
    }.padding(.horizontal, 16).frame(height: 54)
  }

  private var directory: some View {
    let all = articles
    let results =
      query.clean.isEmpty
      ? all
      : all.filter {
        $0.title.localizedCaseInsensitiveContains(query.clean)
          || $0.source.localizedCaseInsensitiveContains(query.clean)
      }
    return VStack(alignment: .leading, spacing: 0) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(L("搜索篇名或出处", "Title or source"), text: $query).textFieldStyle(.plain)
          .focused($focused).onAppear { focused = true }
          .onExitCommand { directoryOpen = false }
        if !query.isEmpty {
          Button {
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }.buttonStyle(.plain)
        }
      }.padding(.horizontal, 10).frame(height: 32).background(.quaternary, in: Capsule()).padding(
        12)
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
      }.buttonStyle(.plain).disabled(s.importingBook).padding(.horizontal, 18).padding(
        .vertical, 13)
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
        .padding(.horizontal, 11).frame(height: 28)
        .background(active ? accent.opacity(0.11) : Color.clear, in: Capsule())
        .contentShape(Capsule())
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }
  var body: some View {
    HStack(spacing: 0) {
      tab(L("阅读", "Read"), active: reading)
      tab(L("词汇", "Words"), active: !reading)
    }.padding(3).controlSurface().fixedSize()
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
