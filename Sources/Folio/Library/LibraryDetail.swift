import SwiftUI

struct LibraryDetail: View {
  @EnvironmentObject private var store: Store

  var body: some View {
    VStack(spacing: 0) {
      DetailControls()
      detail.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }

  @ViewBuilder private var detail: some View {
    if store.scope == .notebook {
      NotebookDetail()
    } else if let entry = store.current {
      WordDetail(word: entry.word) { Page(entry: entry) }.id(entry.id)
    } else if store.library.entries.isEmpty {
      emptyLibrary
    } else {
      let noReviews = store.scope == .due && store.query.clean.isEmpty
      ContentUnavailableView(
        noReviews ? L("暂时没有到期词", "No reviews due") : L("没有匹配的单词", "No matching words"),
        systemImage: noReviews ? "checkmark.circle" : "text.magnifyingglass")
    }
  }

  private var emptyLibrary: some View {
    ContentUnavailableView {
      Label(L("开始收集单词", "Start your collection"), systemImage: "books.vertical")
    } description: {
      Text(L("导入自己的词书，或从内置词书开始。", "Import a book or choose a built-in collection."))
    } actions: {
      Button(L("导入独立词典…", "Import Dictionary…")) { store.addDictionary() }
        .buttonStyle(.sheetSecondary).disabled(store.indexing)
      Button(L("导入词书…", "Import Book…")) { store.choose() }.buttonStyle(.sheetPrimary)
      Button(L("内置词书", "Built-in Books")) { store.panel = .catalog }.buttonStyle(.sheetSecondary)
    }
  }
}

struct BookmarkControl: View {
  @EnvironmentObject private var store: Store
  let entry: Entry

  var body: some View {
    IconAction(
      symbol: entry.starred ? "bookmark.fill" : "bookmark",
      title: entry.starred ? L("取消收藏", "Remove Bookmark") : L("收藏单词", "Add Bookmark")
    ) {
      store.star(entry)
    }
    .foregroundStyle(entry.starred ? Color.indigo : Color.secondary)
    .symbolEffect(.bounce, value: entry.starred)
    .accessibilityIdentifier("folio.bookmark")
  }
}
