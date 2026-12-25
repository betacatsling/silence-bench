import SwiftUI

struct VocabularyList: View {
  @EnvironmentObject private var store: Store
  @LocalState private var selectedInList: UUID?

  private var selection: Binding<UUID?> {
    Binding(
      get: { store.selection },
      set: { id in
        guard id != store.selection else { return }
        selectedInList = id
        store.selection = id
      })
  }

  var body: some View {
    ScrollViewReader { proxy in
      List(store.visible, selection: selection) { entry in
        let stars = store.library.personalStars(entry.word)
        WordListRow(word: entry.word, selected: store.selection == entry.id) {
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
      // AppKit also uses this as the estimate for offscreen rows. A smaller
      // estimate changes the document height mid-bounce and resets the clip.
      .environment(\.defaultMinListRowHeight, 60)
      .task(id: store.selection) { [id = store.selection] in
        // Clicks and arrow keys already scroll the native list. Only reveal
        // selections restored or requested from outside the list.
        let local = selectedInList
        selectedInList = nil
        guard let id, id != local else { return }
        await Task.yield()
        if !Task.isCancelled, id == store.selection { proxy.scrollTo(id) }
      }
      // Keep a stable list while typing. Switching between filtered results and
      // the full collection must not insert rows into the outgoing native list.
      .id(store.query.isEmpty)
    }
  }
}
