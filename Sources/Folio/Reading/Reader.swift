import SwiftUI

struct Reader<Words: View, Detail: View>: View {
  @Environment(\.benchAccent) private var accent: Color
  @Environment(\.accessibilityReduceMotion) private var reduced
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  let article: ReadingArticle?
  // Retain the last location only while browsing that article's vocabulary.
  // Resolve its ID in the current library so edits and removals stay visible.
  private var displayed: ReadingArticle? {
    if let article { return article }
    guard let id = store.vocabularyArticle else { return nil }
    return store.article(id)
  }
  let sidebarHidden: Bool
  @Environment(\.listHeadingInset) private var leading
  @Environment(\.sidebarInset) private var inset
  let showsTabs: Bool
  @Binding var inspector: Bool
  @ViewBuilder let words: Words
  @ViewBuilder let detail: Detail
  @LocalState private var query = ""
  @LocalState private var directoryOpen = false
  // A newly mounted inspector needs the outgoing mode even after the parent
  // finished updating. Never reuse the last quote when switching words.
  @LocalState private var passageChange: (from: PassageSelection, to: PassageSelection)?
  @LocalState private var picked: ReadingMark?
  @LocalState private var pickedArticle: UUID?
  @FocusState private var focused: Bool
  @LocalState private var jump: ReadingJump?
  @AppStorage("readingFont") private var size = 20.0

  private var selected: ReadingMark? {
    guard let article = displayed else { return nil }
    if let picked, pickedArticle == article.id { return picked }
    let active = store.reading ?? store.vocabularyPoint
    return article.marks.first { $0.id == active?.markID } ?? article.marks.first
  }

  var body: some View {
    let mark = selected
    let selection = PassageSelection(
      reading: article != nil, entry: article == nil ? store.selection : mark?.entryID,
      mark: mark?.id, notebookWord: store.notebookSelection)
    let previous = selection == passageChange?.to ? passageChange?.from : passageChange?.to
    let origin = displayed.flatMap { article in
      mark.map { PassageOrigin(article: article, mark: $0, previous: previous) }
    }
    // During study keep only the already open article and its position.
    // The vocabulary list and editable word page can both be released.
    let showLibrary = !store.studying
    ReadingSplit(
      reading: article != nil, inspecting: inspector, sidebarHidden: sidebarHidden,
      wordOrigin: previous?.reading
    ) {
      if showLibrary { words }
    } detail: {
      if showLibrary { detail.environment(\.passageOrigin, origin) }
    } text: {
      if let displayed {
        VStack(spacing: 0) {
          controls(displayed)
          TextColumn {
            ReadingText(
              article: displayed, active: mark, jump: jump, size: size, choose: select)
          }
        }
      }
    } inspector: {
      if let displayed, let mark {
        WordInspector(
          article: displayed, mark: mark,
          goBack: {
            jump = ReadingJump(articleID: displayed.id, range: mark.range, indicate: true)
          },
          finish: { picked = nil }
        ).environment(\.passageOrigin, origin).id(mark.id)
      } else if displayed != nil {
        ContentUnavailableView(
          L("选择原文中的词语", "Select a word in the article"), systemImage: "text.magnifyingglass",
          description: Text(L("选中后在这里查看释义。", "Its definition will appear here.")))
      }
    }
    .environment(\.changingWord, previous?.reading == selection.reading && previous != selection)
    .onChange(of: selection, initial: true) { old, new in passageChange = (old, new) }
    .overlay(alignment: .topLeading) {
      ZStack {
        if article != nil || showsTabs {
          let left = inset + leading
          PaneMotion(reading: false, destination: left) {
            ReadingTabs(reading: article != nil) {
              if let article {
                store.showVocabulary(article, selected: selected?.entryID)
              } else if let book = store.scope.book {
                store.showReader(book)
              }
            }
            .disabled(article == nil && store.importingBook)
          }
          .frame(width: ReadingTabs.width, height: ControlMetrics.barHeight)
          .offset(x: left)
          .transition(.opacity)
        }
      }
      .animation(Motion.feedback.animation(reduced: reduced), value: article != nil || showsTabs)
    }
    .ignoresSafeArea(.container, edges: .top)
    .onChange(of: article?.id, initial: true) { _, _ in focusArticle() }
  }

  private func focusArticle() {
    picked = nil
    jump = nil
    guard let article else {
      directoryOpen = false
      query = ""
      return
    }
    if let id = store.reading?.markID, let mark = article.marks.first(where: { $0.id == id }) {
      jump = ReadingJump(articleID: article.id, range: mark.range)
    } else if let range = store.reading?.selection {
      pickedArticle = article.id
      picked = ReadingMark(range: range, word: article.string(range))
      jump = ReadingJump(articleID: article.id, range: range)
    }
  }

  private func select(_ range: NSRange) {
    guard let article else { return }
    let matches = article.marks.filter { $0.range == range }
    if let first = matches.first {
      let hit =
        matches.firstIndex { $0.id == selected?.id }.map { matches[($0 + 1) % matches.count] }
        ?? first
      picked = nil
      store.openReading(ReadingPoint(articleID: article.id, markID: hit.id))
    } else {
      pickedArticle = article.id
      picked = ReadingMark(range: range, word: article.string(range))
    }
  }

  private func controls(_ article: ReadingArticle) -> some View {
    ControlBar {
      Color.clear.frame(width: ReadingTabs.width)
      ColumnTools(anchor: .afterTabs) {
        IconAction(symbol: "books.vertical", title: L("文章目录", "Articles")) {
          directoryOpen = true
        }.controlSurface()
          .popover(isPresented: $directoryOpen, arrowEdge: .bottom) {
            directory(article).frame(width: 290, height: 420)
          }
          .keyboardShortcut(store.reading == nil ? nil : settings.shortcuts[.search])
      }
      Spacer(minLength: 0)
      ColumnTools(anchor: .trailing) {
        ToolGroup {
          ToolMenu(symbol: "textformat.size", title: L("字号与场景", "Text size and sections")) {
            Button(L("放大字号", "Larger text")) { size = min(30, size + 1) }.disabled(size >= 30)
            Button(L("缩小字号", "Smaller text")) { size = max(15, size - 1) }.disabled(size <= 15)
            Button(L("默认字号", "Default size")) { size = 20 }
            let sections = article.styles.filter { $0.kind == .heading }
            if !sections.isEmpty {
              Divider()
              Section(L("跳到场景", "Go to section")) {
                ForEach(sections, id: \.range.location) { section in
                  Button(article.string(section.range)) {
                    jump = ReadingJump(articleID: article.id, range: section.range, indicate: true)
                  }
                }
              }
            }
          }
          IconAction(symbol: "sidebar.right", title: L("显示或隐藏释义", "Toggle definitions")) {
            inspector.toggle()
          }
          .foregroundStyle(inspector ? accent : Color.primary)
        }
      }
    }
    .padding(.leading, leading - ControlMetrics.inset)
  }

  private func directory(_ article: ReadingArticle) -> some View {
    let all = store.articles(in: article.book)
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
            ForEach(results) { result in
              Button {
                directoryOpen = false
                if result.id != article.id { store.chooseReadingArticle(result) }
              } label: {
                ArticleRow(article: result).padding(.horizontal, 9)
                  .background(
                    result.id == article.id ? accent.opacity(0.10) : Color.clear,
                    in: .rect(cornerRadius: 8)
                  )
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).id(result.id)
            }
          }.padding(.horizontal, 8)
        }.onAppear { proxy.scrollTo(article.id) }
      }
      Divider().padding(.horizontal, 14)
      HStack {
        Button {
          directoryOpen = false
          store.chooseArticles(article.book)
        } label: {
          Label(L("导入文章…", "Import articles…"), systemImage: "square.and.arrow.down")
        }
        Spacer()
        if store.importingBook {
          ProgressView().controlSize(.small)
        } else if store.library.entries.contains(where: {
          $0.book == article.book && !$0[Entry.sourcePathKey].isEmpty
        }) {
          Button {
            directoryOpen = false
            store.linkSources(article.book)
          } label: {
            Image(systemName: "link.badge.plus").frame(width: 26, height: 24)
          }.help(L("载入尚未导入的原文", "Import missing sources"))
        }
      }.buttonStyle(ToolActionStyle()).disabled(store.importingBook)
        .padding(.horizontal, 12).frame(height: ControlMetrics.height).controlSurface(
          interactive: false
        ).padding(10)
    }.onDisappear { query = "" }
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
