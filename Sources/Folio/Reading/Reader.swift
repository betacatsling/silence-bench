import SwiftUI

struct Reader: View {
  @EnvironmentObject var s: Store
  let article: ReadingArticle
  @LocalState private var query = ""
  @LocalState private var columns: NavigationSplitViewVisibility = .automatic
  @LocalState private var list = false
  @LocalState private var inspector = true
  @LocalState private var picked: ReadingMark?
  @LocalState private var pickedArticle: UUID?
  @LocalState private var searching = false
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
    NavigationSplitView(columnVisibility: $columns) {
      directory.navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 305)
    } detail: {
      GeometryReader { geo in
        HStack(spacing: 0) {
          VStack(spacing: 0) {
            controls.padding(.top, columns == .detailOnly ? 38 : 0)
            ZStack {
              ReadingText(
                article: article, active: selected?.id, jump: jump, size: size, choose: select
              )
              .opacity(list ? 0 : 1).allowsHitTesting(!list).accessibilityHidden(list)
              if list { markList }
            }
          }.frame(maxWidth: .infinity)
          if inspector, let selected {
            Divider()
            WordInspector(
              article: article, mark: selected,
              goBack: {
                list = false
                jump = ReadingJump(range: selected.range)
              }, finish: { picked = nil }
            )
            .id(selected.id)
            .frame(width: min(465, max(310, geo.size.width * 0.40)))
          }
        }
      }.ignoresSafeArea(.container, edges: .top)
        .background(Color(nsColor: .textBackgroundColor))
    }
    .onAppear { focusArticle() }
    .onChange(of: article.id) { focusArticle() }
  }

  private func focusArticle() {
    picked = nil
    list = false
    jump = nil
    UserDefaults.standard.set(article.id.uuidString, forKey: "reading.\(article.book)")
    if let id = s.reading?.markID, let mark = article.marks.first(where: { $0.id == id }) {
      jump = ReadingJump(range: mark.range)
      inspector = true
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

  private func tab(_ title: String, showsList: Bool) -> some View {
    let active = list == showsList
    return Button {
      if !showsList && list, let selected { jump = ReadingJump(range: selected.range) }
      if showsList { picked = nil }
      list = showsList
    } label: {
      Text(title).font(.system(size: 13, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? accent : .secondary)
        .padding(.horizontal, 11).frame(height: 28)
        .background(active ? accent.opacity(0.11) : Color.clear, in: Capsule())
        .contentShape(Capsule())
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }

  private var controls: some View {
    HStack(spacing: 5) {
      Button {
        s.reading = nil
      } label: {
        Label(s.studying ? L("继续学习", "Resume") : L("词库", "Words"), systemImage: "chevron.left")
          .font(.system(size: 13, weight: .medium)).padding(.horizontal, 12)
          .frame(height: 34).contentShape(Capsule())
      }.buttonStyle(.plain).controlSurface().fixedSize()
      Spacer(minLength: 0)
      HStack(spacing: 0) {
        tab(L("阅读", "Read"), showsList: false)
        tab(L("划词 \(article.marks.count)", "Marks \(article.marks.count)"), showsList: true)
      }.padding(3).controlSurface().fixedSize()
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
                  list = false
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
      HStack(spacing: 6) {
        if searching {
          HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("搜索篇名或出处", "Title or source"), text: $query).textFieldStyle(.plain)
              .focused($focused).onAppear { focused = true }
              .onExitCommand {
                query = ""
                searching = false
              }
            Button {
              query = ""
              searching = false
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }.buttonStyle(.plain)
          }.padding(.horizontal, 10).frame(height: 32).background(.quaternary, in: Capsule())
        } else {
          VStack(alignment: .leading, spacing: 3) {
            Text(article.book).font(.system(size: 14, weight: .semibold)).lineLimit(1).help(
              article.book)
            Text(L("\(all.count) 篇文章", "\(all.count) articles")).font(.system(size: 12))
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          IconAction(symbol: "magnifyingglass", title: ShortcutAction.search.title) {
            searching = true
          }
          .controlSurface()
        }
      }.frame(height: 54).padding(.horizontal, 16).padding(.top, 48)
        .background(
          Button("") {
            searching = true
            focused = true
          }.keyboardShortcut(s.shortcuts[.search]).opacity(0))
      ScrollViewReader { proxy in
        List(
          selection: Binding<UUID?>(
            get: { article.id },
            set: { value in
              if let value, value != article.id { s.reading = ReadingPoint(articleID: value) }
            })
        ) {
          ForEach(results) { a in
            ArticleRow(article: a).tag(a.id).id(a.id)
          }
        }.listStyle(.sidebar)
          .onAppear { proxy.scrollTo(article.id) }
          .onChange(of: article.id) { proxy.scrollTo(article.id) }
      }
      Divider().padding(.horizontal, 14)
      HStack {
        Button {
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
            s.linkSources(article.book)
          } label: {
            Image(systemName: "link.badge.plus").frame(width: 26, height: 24)
          }.help(L("载入尚未导入的原文", "Import missing sources"))
        }
      }.buttonStyle(.plain).disabled(s.importingBook).padding(.horizontal, 18).padding(
        .vertical, 13)
    }.ignoresSafeArea(.container, edges: .top)
  }

  @ViewBuilder private var markList: some View {
    if article.marks.isEmpty {
      ContentUnavailableView(
        L("还没有划词", "No highlights"), systemImage: "highlighter",
        description: Text(
          L("回到阅读，选中一个单词或短语即可添加。", "Select text in the article to add a highlight.")))
    } else {
      ScrollViewReader { proxy in
        List(
          selection: Binding<UUID?>(
            get: { selected?.id },
            set: { id in
              guard let id else { return }
              picked = nil
              inspector = true
              s.reading = ReadingPoint(articleID: article.id, markID: id)
            })
        ) {
          ForEach(article.marks) { mark in
            let entry = mark.entryID.flatMap(s.entry)
            let meaning = entry?["meaning"] ?? ""
            VStack(alignment: .leading, spacing: 5) {
              HStack {
                Text(entry?.word ?? mark.word).font(
                  .system(size: 17, weight: .semibold, design: .serif))
                Spacer()
                Text(article.scene(at: mark.range.location)).font(.caption).foregroundStyle(
                  .secondary
                ).lineLimit(1)
              }
              Text(
                meaning.isEmpty
                  ? article.example(for: mark).replacingOccurrences(of: "**", with: "") : meaning
              ).foregroundStyle(.secondary)
                .lineLimit(2)
            }.padding(.vertical, 6).tag(mark.id).id(mark.id)
              .contextMenu {
                Button(L("回到原句", "Show in text")) {
                  picked = nil
                  s.reading = ReadingPoint(articleID: article.id, markID: mark.id)
                  list = false
                  jump = ReadingJump(range: mark.range)
                }
              }
          }
        }.listStyle(.inset).onAppear { if let selected { proxy.scrollTo(selected.id) } }
      }
    }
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
          Text(article.source.components(separatedBy: " · ").first ?? article.source)
            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
      Text("\(article.marks.count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
    }.padding(.vertical, 5).help(article.source)
  }
}
