import SwiftUI

struct WindowDialogs: ViewModifier {
  @EnvironmentObject private var store: Store

  func body(content: Content) -> some View {
    content
      .sheet(item: $store.panel) { panel in
        switch panel {
        case .rename(let book): RenameBook(book: book)
        case .create(let entry): NewWord(entry: entry)
        case .load(let data): ImportView(data: data)
        case .catalog: Catalog()
        }
      }
      .alert(appDisplayName, isPresented: presented($store.error)) {
        Button(L("好", "OK"), role: .cancel) {}
      } message: {
        Text(store.error ?? "")
      }
      .alert(
        store.pendingRemoval?.title ?? "", isPresented: presented($store.pendingRemoval),
        presenting: store.pendingRemoval
      ) { removal in
        Button(removal.button, role: .destructive) { store.confirm(removal) }
        Button(L("取消", "Cancel"), role: .cancel) {}
      } message: { removal in
        Text(removal.message)
      }
  }
}

@MainActor private func presented<Item>(_ item: Binding<Item?>) -> Binding<Bool> {
  Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
}

extension Removal {
  fileprivate var title: String {
    switch self {
    case .entry(let entry): L("删除“\(entry.word)”？", "Delete “\(entry.word)”?")
    case .book(let book): L("移除词书“\(book)”？", "Remove “\(book)”?")
    case .notebook(let item):
      L("将“\(item.word)”移出单词本？", "Remove “\(item.word)” from Notebook?")
    }
  }

  fileprivate var button: String {
    switch self {
    case .entry: L("删除", "Delete")
    case .book: L("移除词书", "Remove Book")
    case .notebook: L("移出单词本", "Remove")
    }
  }

  fileprivate var message: String {
    switch self {
    case .entry:
      L(
        "此词的学习进度也会删除。原始词书文件不受影响。",
        "This also deletes study progress for this entry. The original file stays unchanged.")
    case .book:
      L(
        "将先备份所有数据。原始词书文件不受影响。",
        "A backup will be made first. The original file stays unchanged.")
    case .notebook:
      L(
        "单词本里的原句、释义和笔记也会移除。词书和复习进度会保留。",
        "Saved passages, meanings and notebook notes will also be removed. Book entries and schedules will be kept."
      )
    }
  }
}
