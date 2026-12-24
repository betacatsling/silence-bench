import SwiftUI

struct RenameBook: View {
  @EnvironmentObject var s: Store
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
      HStack {
        Spacer()
        Button(L("取消", "Cancel")) { s.panel = nil }.keyboardShortcut(.cancelAction)
          .buttonStyle(ActionStyle(prominent: false, compact: true))
        Button(L("重命名", "Rename")) {
          do {
            try s.renameBook(book, to: name)
            s.panel = nil
          } catch { message = error.localizedDescription }
        }.keyboardShortcut(.defaultAction).buttonStyle(ActionStyle(compact: true)).disabled(
          name.clean.isEmpty || name.clean == book)
      }
    }.frame(width: 360).padding(22)
  }
}
