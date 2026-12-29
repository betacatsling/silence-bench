import SwiftUI

struct LibraryDetail: View {
  @EnvironmentObject private var store: Store
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    // The study cursor can already point at a different word while its
    // cover is opening. Keep the library tied to its own selected row.
    let entry = store.selection.flatMap(store.entry)
    let draft = store.activeWordDraft
    ZStack {
      if let draft {
        WordEditor(draft: draft).id(draft.entry.id)
          .transition(.opacity.combined(with: .offset(y: 14)))
      } else {
        VStack(spacing: 0) {
          DetailControls(entry: entry)
          detail(entry).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.transition(.opacity)
      }
    }
    .animation(Motion.selection.animation(reduced: reduced), value: draft != nil)
  }

  @ViewBuilder private func detail(_ entry: Entry?) -> some View {
    if store.scope == .notebook {
      NotebookDetail()
    } else if let entry {
      WordDetail(word: entry.word, entryID: entry.id) { Page(entry: entry) }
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
