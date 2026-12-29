import SwiftUI

struct ListHeading: View {
  @Environment(\.benchAccent) private var accent: Color
  @Environment(\.accessibilityReduceMotion) private var reduced
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  @Environment(\.listHeadingInset) private var leading
  @Environment(\.columnWidth) private var columnWidth
  @Environment(\.sidebarInset) private var inset
  let showsTabs: Bool
  @Binding var searching: Bool
  @Binding var showsDetail: Bool
  @FocusState var focused: Bool

  private func openSearch() {
    if searching { focused = true } else { searching = true }
  }

  private func closeSearch() {
    store.query = ""
    searching = false
  }

  var body: some View {
    let expanded = searching || !store.query.isEmpty
    let width =
      columnWidth - ReadingTabs.leadingInset(sidebarHidden: inset == 0)
      - ControlMetrics.inset
    VStack(spacing: 0) {
      ControlBar {
        ZStack(alignment: .trailing) {
          if !expanded { heading.transition(.opacity) }
          Color.clear.frame(height: ControlMetrics.height).allowsHitTesting(false)
        }
        .animation(Motion.Response.disclosure.animation(reduced: reduced), value: expanded)
      }
      // A glass container composites its children as one surface. Keep the
      // moving field above it so the native capsule can animate independently.
      .overlay {
        SearchReveal(
          control: expanded
            ? SearchControl(
              prompt: L("搜索", "Search"), query: $store.query, focused: $focused,
              alwaysShowClear: true, targetWidth: width, clear: closeSearch, close: closeSearch)
            : nil
        )
        .frame(height: ControlMetrics.height)
        .padding(.horizontal, ControlMetrics.inset)
        .allowsHitTesting(expanded).accessibilityHidden(!expanded)
      }
      .padding(.leading, leading - ControlMetrics.inset)
      .background(
        Button("", action: openSearch).keyboardShortcut(
          store.reading == nil ? settings.shortcuts[.search] : nil
        )
        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
      )
      .onChange(of: store.scope) { searching = false }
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

  private var heading: some View {
    HStack(spacing: ControlMetrics.spacing) {
      if showsTabs {
        Color.clear.frame(width: ReadingTabs.width)
      } else {
        VStack(alignment: .leading, spacing: 2) {
          Text(store.scope.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
          let count = store.scope == .notebook ? store.marked.count : store.visible.count
          Text(L("\(count) 个词条", "\(count) entries")).font(.system(size: 12))
            .foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).help(store.scope.title)
      }
      Spacer(minLength: 0)
      ToolGroup {
        IconAction(
          symbol: "magnifyingglass", title: ShortcutAction.search.title, action: openSearch)
        IconAction(symbol: "sidebar.right", title: L("显示或隐藏详情", "Toggle details")) {
          showsDetail.toggle()
        }
        .foregroundStyle(showsDetail ? accent : Color.primary)
      }
    }
  }
}

struct DetailControls: View {
  @EnvironmentObject private var store: Store
  let entry: Entry?
  var body: some View {
    ControlBar {
      IconAction(symbol: "square.and.pencil", title: ShortcutAction.newWord.title) { store.new() }
        .controlSurface()
      Spacer(minLength: 0)
      ColumnTools(anchor: .trailing) {
        ToolGroup {
          if let entry {
            IconAction(symbol: "pencil", title: L("编辑词条", "Edit entry")) { store.editWord(entry) }
          }
          ToolMenu(symbol: "ellipsis", title: L("更多操作", "More actions")) {
            if store.canPerformWordAction(.copyWord) {
              Button(ShortcutAction.copyWord.title) { store.performWordAction(.copyWord) }
              Divider()
            }
            if let book = store.scope.book {
              Button(L("重命名词书…", "Rename Book…")) { store.panel = .rename(book) }.disabled(
                store.importingBook)
              Divider()
            }
            Button(L("导出当前列表…", "Export list…")) { store.export(backup: false) }
            Button(L("备份所有词书…", "Back up library…")) { store.export(backup: true) }
            if let entry {
              Divider()
              Button(L("删除单词…", "Delete word…"), role: .destructive) {
                store.pendingRemoval = .entry(entry)
              }
            }
          }
        }
        if let entry, store.scope != .notebook {
          NotebookAction(word: entry.word, source: store.notebookSource(entry))
        }
      }
    }
  }
}
