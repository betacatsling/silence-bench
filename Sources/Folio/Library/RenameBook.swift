import SwiftUI

struct RenameBook: View {
  @EnvironmentObject private var store: Store
  let book: String
  @LocalState private var name: String
  @LocalState private var message = ""
  init(book: String) {
    self.book = book
    _name = LocalState(initialValue: book)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label(L("重命名词书", "Rename Book"), systemImage: "book.closed").font(.title3.bold())
      TextField(L("词书名称", "Book name"), text: $name).controlSize(.large)
        .onChange(of: name) { message = "" }
      if !message.isEmpty { Text(message).foregroundStyle(.red) }
      SheetActions(
        confirmTitle: L("重命名", "Rename"), disabled: name.clean.isEmpty || name.clean == book,
        cancel: { store.panel = nil }
      ) {
        do {
          try store.renameBook(book, to: name)
          store.panel = nil
        } catch { message = error.localizedDescription }
      }.frame(maxWidth: .infinity, alignment: .trailing)
    }.frame(width: 360).padding(22)
  }
}
