import SwiftUI

struct AppCommands: Commands {
  @ObservedObject var store: Store
  @ObservedObject var updates: UpdateController
  @ObservedObject var settings: AppSettings

  @FocusedBinding(\.librarySidebarHidden) private var sidebarHidden

  var body: some Commands {
    CommandGroup(before: .sidebar) {
      Button(sidebarHidden == true ? L("显示边栏", "Show Sidebar") : L("隐藏边栏", "Hide Sidebar")) {
        sidebarHidden?.toggle()
      }
      .keyboardShortcut("s", modifiers: [.control, .command])
      .disabled(sidebarHidden == nil)
    }
    CommandGroup(after: .appInfo) {
      Button(updates.phase.menuTitle, action: updates.perform)
        .disabled(updates.phase.busy || (updates.phase.actionable && !store.canRestart))
    }
    CommandGroup(replacing: .newItem) {
      Button(ShortcutAction.newWord.title) { store.new() }
        .keyboardShortcut(settings.shortcuts[.newWord])
      Button(L("导入文章…", "Import Articles…")) { store.chooseArticles() }
        .disabled(store.importingBook || store.panel != nil)
      Button(L("导入独立词典…", "Import Dictionary…")) { store.addDictionary() }.disabled(
        store.indexing)
      Button(ShortcutAction.importBook.title) { store.choose() }
        .keyboardShortcut(settings.shortcuts[.importBook]).disabled(store.importingBook)
      Button(ShortcutAction.catalog.title) { store.panel = .catalog }
        .keyboardShortcut(settings.shortcuts[.catalog])
      Divider()
      Button(ShortcutAction.exportList.title) { store.export(backup: false) }
        .keyboardShortcut(settings.shortcuts[.exportList])
      Button(L("备份所有词书与进度…", "Back Up Library and Progress…")) { store.export(backup: true) }
      Button(L("在访达中显示数据", "Show Data in Finder")) {
        NSWorkspace.shared.activateFileViewerSelecting([Library.file])
      }
    }
    CommandMenu(L("学习", "Study")) {
      Menu(L("切换词书", "Switch Book")) {
        BookOptions().environmentObject(store).environmentObject(settings)
      }
      Button(ShortcutAction.library.title) { store.browse() }
        .keyboardShortcut(settings.shortcuts[.library])
      StudyButton(store: store) { Text($0) }
        .keyboardShortcut(settings.shortcuts[.start])
      Divider()
      Group {
        ForEach(ShortcutAction.word, id: \.self) { action in
          Button(action.title) { store.performWordAction(action) }
            .keyboardShortcut(settings.shortcuts.menuKey(action))
            .disabled(!store.canPerformWordAction(action))
        }
        Button(L("删除单词…", "Delete Word…")) {
          store.pendingRemoval = store.current.map(Removal.entry)
        }
        .keyboardShortcut(.delete).disabled(store.studying || store.current == nil)
      }.disabled(store.selectedWord == nil || store.panel != nil)
    }
  }
}

/// The menu shortcut and sidebar must perform the same action when reading during study.
struct StudyButton<Content: View>: View {
  @ObservedObject var store: Store
  @ViewBuilder let label: (String) -> Content

  var body: some View {
    let title = store.studying ? L("继续学习", "Resume") : ShortcutAction.start.title
    Button(action: store.resumeOrStart) { label(title) }
      .disabled(!store.canResumeOrStart)
      .help(
        store.scope.book == nil
          ? L("请在「我的词书」中选择词书或章节", "Select a book or chapter under My Books.")
          : title)
  }
}
