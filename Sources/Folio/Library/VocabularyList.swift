import SwiftUI

struct VocabularyList: View {
  // Study releases the browser's array immediately. Keep this render's
  // input until the outgoing list is covered by the new page.
  let entries: [Entry]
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
      List(entries, selection: selection) { entry in
        WordListRow(word: entry.word, selected: store.selection == entry.id) {
          if store.library.personalStars(entry.word) > 0 {
            Image(systemName: "star.fill").foregroundStyle(.orange).font(.caption)
              .accessibilityLabel(L("已加入单词本", "In Notebook"))
          }
        } subtitle: {
          Text(entry[.meaning].isEmpty ? entry[.definition] : entry[.meaning])
        }
        .tag(entry.id)
        .prefetchDictionary(entry.word)
        .contextMenu {
          let source = store.notebookSource(entry)
          let item = store.library.notebook?[entry.word.normal]
          if let item, item.saved(source) != nil {
            Button(L("移出单词本…", "Remove from Notebook…")) {
              store.pendingRemoval = .notebook(item)
            }
          } else {
            Button(item == nil ? L("加入单词本", "Add to Notebook") : L("收录本句", "Save passage")) {
              store.addToNotebook(entry.word, excerpt: source)
            }
          }
          Button(L("朗读", "Listen")) { store.speak(entry.word) }
          Button(L("删除…", "Delete…"), role: .destructive) { store.pendingRemoval = .entry(entry) }
        }
      }
      .listStyle(.inset).scrollContentBackground(.hidden)
      .modifier(WordSelectionTrack(selection: store.selection))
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
