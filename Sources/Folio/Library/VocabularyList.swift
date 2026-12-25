import SwiftUI

struct VocabularyList: View {
  @EnvironmentObject private var store: Store

  var body: some View {
    ScrollViewReader { proxy in
      List(store.visible, selection: $store.selection) { entry in
        let stars = store.library.personalStars(entry.word)
        WordListRow(word: entry.word) {
          if entry.due(store.now) { Circle().fill(.green).frame(width: 7, height: 7) }
          if stars > 0 {
            HStack(spacing: 2) {
              Image(systemName: "star.fill")
              Text(String(stars))
            }.foregroundStyle(.orange).font(.caption)
          }
          if entry.starred {
            Image(systemName: "bookmark.fill").foregroundStyle(.indigo).font(.caption)
          }
        } subtitle: {
          Text(entry[.meaning].isEmpty ? entry[.definition] : entry[.meaning])
        }
        .tag(entry.id)
        .prefetchDictionary(entry.word)
        .contextMenu {
          Button(entry.starred ? L("取消收藏", "Remove Bookmark") : L("添加收藏", "Add Bookmark")) {
            store.star(entry)
          }
          Button(L("朗读", "Listen")) { store.speak(entry.word) }
          Button(L("删除…", "Delete…"), role: .destructive) { store.pendingRemoval = .entry(entry) }
        }
      }
      .listStyle(.inset).scrollContentBackground(.hidden)
      .task(id: store.selection) {
        // Let NSTableView finish its selection delegate before scrolling.
        await Task.yield()
        if !Task.isCancelled, let id = store.selection { proxy.scrollTo(id) }
      }
      // Keep a stable list while typing. Switching between filtered results and
      // the full collection must not insert rows into the outgoing native list.
      .id(store.query.isEmpty)
    }
  }
}
