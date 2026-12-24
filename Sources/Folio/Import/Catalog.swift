import SwiftUI

struct Catalog: View {
  @EnvironmentObject var s: Store
  @LocalState var message = ""
  let titles = ["高频英语 3000", "大学英语四级", "大学英语六级", "考研英语", "雅思", "托福", "GRE"]
  let tags = ["", "cet4", "cet6", "ky", "ielts", "toefl", "gre"]
  static let books: [[[String: String]]] = (0..<7).map { i in
    if i == 0 { return Array(Lexicon.rows.prefix(3000)) }
    let t = ["", "cet4", "cet6", "ky", "ielts", "toefl", "gre"][i]
    return Lexicon.rows.filter { ($0["tags"] ?? "").split(separator: " ").contains(Substring(t)) }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("内置词书", "Built-in Books")).font(.title2.bold())
      Text(
        L("按 ECDICT 的词频与考试标签整理，可离线使用。", "Offline books based on ECDICT frequency and exam tags.")
      ).foregroundStyle(.secondary)
      ForEach(titles.indices, id: \.self) { i in
        let b = titles[i]
        HStack {
          Image(systemName: "book.closed.fill").font(.title2).foregroundStyle(accent)
          Text(
            L(
              b,
              [
                "English Top 3000", "CET-4", "CET-6", "Graduate Entrance English", "IELTS", "TOEFL",
                "GRE",
              ][i])
          ).font(.headline)
          Spacer()
          Text(L("\(Self.books[i].count) 词", "\(Self.books[i].count) words")).foregroundStyle(
            .secondary)
          Button(s.books.contains(b) ? L("打开", "Open") : L("添加", "Add")) {
            do {
              if !s.books.contains(b) {
                var lib = s.library
                lib.entries += Self.books[i].map { Entry(book: b, data: $0) }
                try s.commit(lib)
              }
              s.panel = nil
              s.openBook(b)
            } catch { message = error.localizedDescription }
          }.buttonStyle(ActionStyle(prominent: false, compact: true)).disabled(
            Self.books[i].isEmpty)
        }
      }
      HStack {
        Text(message).foregroundStyle(.red)
        Spacer()
        Button(L("完成", "Done")) { s.panel = nil }.keyboardShortcut(.cancelAction)
          .buttonStyle(ActionStyle(prominent: false, compact: true))
      }
    }.padding(26).frame(width: 450)
  }
}
