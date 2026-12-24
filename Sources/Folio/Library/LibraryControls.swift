import SwiftUI

extension View {
  @ViewBuilder func controlSurface() -> some View {
    if #available(macOS 26.0, *) {
      self.glassEffect(.regular, in: .capsule)
    } else {
      self.background(.regularMaterial, in: Capsule())
    }
  }
}

struct IconAction: View {
  let symbol: String
  let title: String
  let action: () -> Void
  @LocalState var hover = false
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 15, weight: .medium))
        .frame(width: 34, height: 34).contentShape(Circle())
        .background(Color.primary.opacity(hover ? 0.08 : 0), in: Circle())
    }.buttonStyle(.plain).help(title).accessibilityLabel(title).onHover { hover = $0 }
  }
}

struct ListHeading: View {
  @EnvironmentObject var s: Store
  let expandedBook: String?
  @LocalState var searching = false
  @FocusState var focused: Bool

  private var readerBook: String? {
    guard !searching, s.query.isEmpty, let book = s.scope?.book,
      s.library.reading.contains(where: { $0.book == book })
        || s.visible.contains(where: { !$0["原文路径"].isEmpty })
    else { return nil }
    return book
  }

  var body: some View {
    let summary = searching ? nil : s.openBookCounts(expandedBook)?.summary
    let reader = readerBook
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        if searching || !s.query.isEmpty {
          HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L("搜索", "Search"), text: $s.query).textFieldStyle(.plain)
              .focused($focused).onAppear { focused = true }
              .onExitCommand {
                s.query = ""
                searching = false
              }
            Button {
              s.query = ""
              searching = false
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }.buttonStyle(.plain)
          }.padding(.horizontal, 10).frame(height: 32).background(.quaternary, in: Capsule())
        } else {
          if let book = reader {
            ReadingTabs(reading: false) { s.showReader(book) }.disabled(s.importingBook)
          } else {
            VStack(alignment: .leading, spacing: 2) {
              Text(s.scope?.title ?? L("全部单词", "All Words")).font(
                .system(size: 14, weight: .semibold)
              )
              .lineLimit(1)
              let count = s.scope == .notebook ? s.marked.count : s.visible.count
              if let summary {
                bookSummary(summary)
              } else {
                Text(L("\(count) 个词条", "\(count) entries")).font(.system(size: 12))
                  .foregroundStyle(.secondary)
              }
            }.help(s.scope?.title ?? "")
          }
          Spacer(minLength: 0)
          IconAction(symbol: "magnifyingglass", title: ShortcutAction.search.title) {
            searching = true
          }
          .controlSurface()
        }
      }.frame(height: 54).padding(.horizontal, 16)
        .background(
          Button("") {
            searching = true
            focused = true
          }.keyboardShortcut(s.shortcuts[.search]).opacity(0)
        )
        .onChange(of: s.scope) { searching = false }
      if reader != nil, let summary {
        bookSummary(summary).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 17).padding(.bottom, 9)
      }
      if let id = s.vocabularyArticle, let article = s.article(id) {
        HStack(spacing: 6) {
          Image(systemName: "book.pages")
          Text(article.title).lineLimit(1).help(article.title)
          Spacer(minLength: 0)
          Button {
            s.clearArticleFilter()
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          }.buttonStyle(.plain).help(L("显示原范围的词汇", "Show all words in this scope"))
        }.font(.callout.weight(.medium)).foregroundStyle(accent)
          .padding(.horizontal, 17).padding(.bottom, 9)
      }
    }
  }

  private func bookSummary(_ text: String) -> some View {
    Text(text).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
      .lineLimit(1).minimumScaleFactor(0.85).help(text)
  }
}

struct DetailControls: View {
  @EnvironmentObject var s: Store
  var body: some View {
    HStack(spacing: 10) {
      IconAction(symbol: "square.and.pencil", title: ShortcutAction.newWord.title) { s.new() }
        .controlSurface()
      Spacer()
      if s.selectedWord != nil {
        HStack(spacing: 2) {
          IconAction(symbol: "speaker.wave.2", title: ShortcutAction.readWord.title) {
            s.performWordAction(.readWord)
          }
          if s.canPerformWordAction(.readExample) {
            IconAction(symbol: "text.bubble", title: ShortcutAction.readExample.title) {
              s.performWordAction(.readExample)
            }
          }
          IconAction(symbol: "doc.on.doc", title: ShortcutAction.copyWord.title) {
            s.performWordAction(.copyWord)
          }
        }.padding(.horizontal, 4).controlSurface()
      }
      Spacer()
      HStack(spacing: 2) {
        if let e = s.current { BookmarkControl(entry: e) }
        Menu {
          if let book = s.scope?.book {
            Button(L("重命名词书…", "Rename Book…")) { s.panel = .rename(book) }.disabled(
              s.importingBook)
            Divider()
          }
          Button(L("导出当前列表…", "Export list…")) { s.export(backup: false) }
          Button(L("备份所有词书…", "Back up library…")) { s.export(backup: true) }
          if let e = s.current {
            Divider()
            Button(L("删除单词…", "Delete word…"), role: .destructive) { s.removing = e }
          }
        } label: {
          Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).frame(
            width: 34, height: 34
          ).contentShape(Circle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help(
          L("更多操作", "More actions"))
      }.padding(.horizontal, 4).controlSurface()
      if let entry = s.current, s.scope != .notebook {
        NotebookAction(word: entry.word, source: s.notebookSource(entry))
      }
    }.padding(.horizontal, 18).frame(height: 54)
  }
}
