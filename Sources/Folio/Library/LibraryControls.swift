import SwiftUI

struct ListHeading: View {
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  let expandedBook: String?
  @LocalState var searching = false
  @FocusState var focused: Bool

  private func closeSearch() {
    store.query = ""
    searching = false
  }

  private var readerBook: String? {
    guard !searching, store.query.isEmpty, let book = store.scope.book,
      store.hasArticles(in: book)
        || store.visible.contains(where: { !$0[Entry.sourcePathKey].isEmpty })
    else { return nil }
    return book
  }

  var body: some View {
    let summary = searching ? nil : store.openBookCounts(expandedBook)?.summary
    let reader = readerBook
    VStack(spacing: 0) {
      ControlBar {
        if searching || !store.query.isEmpty {
          SearchControl(
            prompt: L("搜索", "Search"), query: $store.query, focused: $focused,
            alwaysShowClear: true, clear: closeSearch, close: closeSearch)
        } else {
          if let book = reader {
            ReadingTabs(reading: false) { store.showReader(book) }.disabled(store.importingBook)
          } else {
            VStack(alignment: .leading, spacing: 2) {
              Text(store.scope.title).font(
                .system(size: 14, weight: .semibold)
              )
              .lineLimit(1)
              let count = store.scope == .notebook ? store.marked.count : store.visible.count
              if let summary {
                bookSummary(summary)
              } else {
                Text(L("\(count) 个词条", "\(count) entries")).font(.system(size: 12))
                  .foregroundStyle(.secondary)
              }
            }.help(store.scope.title)
          }
          Spacer(minLength: 0)
          IconAction(symbol: "magnifyingglass", title: ShortcutAction.search.title) {
            searching = true
          }
          .controlSurface()
        }
      }
      .background(
        Button("") {
          searching = true
          focused = true
        }.keyboardShortcut(store.reading == nil ? settings.shortcuts[.search] : nil)
          .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
      )
      .onChange(of: store.scope) { searching = false }
      if reader != nil, let summary {
        bookSummary(summary).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 17).padding(.bottom, 9)
      }
      if let id = store.vocabularyArticle, let article = store.article(id) {
        HStack(spacing: 6) {
          Image(systemName: "book.pages")
          Text(article.title).lineLimit(1).help(article.title)
          Spacer(minLength: 0)
          Button {
            store.clearArticleFilter()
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
  @EnvironmentObject private var store: Store
  var body: some View {
    ControlBar {
      IconAction(symbol: "square.and.pencil", title: ShortcutAction.newWord.title) { store.new() }
        .controlSurface()
      Spacer(minLength: 0)
      if store.selectedWord != nil || store.current != nil {
        ToolGroup {
          IconAction(symbol: "speaker.wave.2", title: ShortcutAction.readWord.title) {
            store.performWordAction(.readWord)
          }
          if store.current?[.example].isEmpty == false {
            IconAction(symbol: "text.bubble", title: ShortcutAction.readExample.title) {
              store.performWordAction(.readExample)
            }
          }
          IconAction(symbol: "doc.on.doc", title: ShortcutAction.copyWord.title) {
            store.performWordAction(.copyWord)
          }
        }
      }
      Spacer(minLength: 0)
      ToolGroup {
        if let entry = store.current { BookmarkControl(entry: entry) }
        ToolMenu(symbol: "ellipsis", title: L("更多操作", "More actions")) {
          if let book = store.scope.book {
            Button(L("重命名词书…", "Rename Book…")) { store.panel = .rename(book) }.disabled(
              store.importingBook)
            Divider()
          }
          Button(L("导出当前列表…", "Export list…")) { store.export(backup: false) }
          Button(L("备份所有词书…", "Back up library…")) { store.export(backup: true) }
          if let entry = store.current {
            Divider()
            Button(L("删除单词…", "Delete word…"), role: .destructive) {
              store.pendingRemoval = .entry(entry)
            }
          }
        }
      }
      if let entry = store.current, store.scope != .notebook {
        NotebookAction(word: entry.word, source: store.notebookSource(entry))
      }
    }
  }
}
