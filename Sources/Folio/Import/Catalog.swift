import SwiftUI

struct Catalog: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  @LocalState private var message = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("内置词书", "Built-in Books")).font(.title2.bold())
      Text(
        L("按 ECDICT 的词频与考试标签整理，可离线使用。", "Offline books based on ECDICT frequency and exam tags.")
      ).foregroundStyle(.secondary)
      ForEach(Lexicon.books) { book in
        HStack {
          Image(systemName: "book.closed.fill").font(.title2).foregroundStyle(accent)
          Text(L(book.name, book.englishName)).font(.headline)
          Spacer()
          Text(L("\(book.rows.count) 词", "\(book.rows.count) words")).foregroundStyle(.secondary)
          Button(store.books.contains(book.name) ? L("打开", "Open") : L("添加", "Add")) {
            do {
              try store.openBuiltInBook(book)
            } catch { message = error.localizedDescription }
          }.buttonStyle(.sheetSecondary).disabled(book.rows.isEmpty)
        }
      }
      HStack {
        Text(message).foregroundStyle(.red)
        Spacer()
        Button(L("完成", "Done")) { store.panel = nil }.keyboardShortcut(.cancelAction)
          .buttonStyle(.sheetPrimary)
      }
    }.padding(26).frame(width: 450)
  }
}
