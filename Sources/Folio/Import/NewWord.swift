import SwiftUI

struct NewWord: View {
  @EnvironmentObject var s: Store
  @LocalState var entry: Entry
  @LocalState var message = ""
  @LocalState var custom = ""
  @LocalState var extraKeys = [String]()
  func input(_ k: String) -> Binding<String> { Binding(get: { entry[k] }, set: { entry[k] = $0 }) }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(L("新建单词", "New Word")).font(
          .title3.bold())
        Spacer()
        Button(L("取消", "Cancel")) { s.panel = nil }.keyboardShortcut(.cancelAction)
          .buttonStyle(ActionStyle(prominent: false, compact: true))
        Button(L("保存", "Save")) {
          entry.book = entry.book.clean
          entry["word"] = entry.word.clean
          do {
            try s.put(entry)
            if s.studying { s.browse() }
            if !s.visible.contains(where: { $0.id == entry.id }) {
              s.browse()
              s.scope = .book(entry.book)
              s.query = ""
            }
            s.selection = entry.id
            s.panel = nil
          } catch { message = error.localizedDescription }
        }.keyboardShortcut("s").buttonStyle(ActionStyle(compact: true)).disabled(
          entry.word.clean.isEmpty || entry.book.clean.isEmpty)
      }.padding()
      if !message.isEmpty { Text(message).foregroundStyle(.orange) }
      Form {
        Section {
          HStack {
            TextField(L("单词或短语", "Word or phrase"), text: input("word"))
            Button(L("补全释义", "Fill in")) {
              let filled = Lexicon.fill(entry)
              message =
                filled == entry ? L("没有可补全的字段。", "No additional information available.") : ""
              entry = filled
            }
          }
          HStack {
            TextField(L("词书", "Book"), text: $entry.book)
            Menu(L("选择", "Choose")) {
              ForEach(s.books, id: \.self) { b in Button(b) { entry.book = b } }
            }
            .fixedSize()
          }
          TextField(L("分组", "Chapter"), text: input("group"))
          Toggle(
            L("收藏", "Bookmark"),
            isOn: Binding(get: { entry.starred }, set: { entry["star"] = $0 ? "1" : "0" }))
        }
        Section(L("释义", "Definition")) {
          ForEach([7, 8, 1, 9], id: \.self) { i in
            TextField(fieldTitle(i), text: input(fields[i]), axis: .vertical).lineLimit(1...6)
          }
        }
        Section(L("语境", "Context")) {
          ForEach([2, 3, 4, 10, 5, 11], id: \.self) { i in
            TextField(fieldTitle(i), text: input(fields[i]), axis: .vertical).lineLimit(1...6)
          }
          Text(L("例句中用 **单词** 标出需要强调的部分。", "Use **bold** to highlight part of an example."))
            .foregroundStyle(.secondary)
        }
        Section(L("自定义字段", "Custom fields")) {
          ForEach(extraKeys, id: \.self) { k in TextField(k, text: input(k), axis: .vertical) }
          HStack {
            TextField(L("字段名称", "Field name"), text: $custom)
            Button(L("添加", "Add")) {
              extraKeys.append(custom.clean)
              custom = ""
            }.disabled(custom.clean.isEmpty || (fields + extraKeys + labels).contains(custom.clean))
          }
        }
      }.formStyle(.grouped)
    }.frame(width: 550, height: 560).onAppear { extraKeys = entry.extra }
  }
}
