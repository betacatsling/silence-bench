import SwiftUI

struct NewWord: View {
  @EnvironmentObject private var store: Store
  @LocalState var entry: Entry
  @LocalState private var message = ""
  @LocalState private var custom = ""
  @LocalState private var extraKeys = [String]()

  private func input(_ key: String) -> Binding<String> {
    Binding(get: { entry[key] }, set: { entry[key] = $0 })
  }

  private func save() {
    entry.book = entry.book.clean
    entry[.word] = entry.word.clean
    do {
      try store.put(entry)
      store.selectSavedEntry(entry)
      store.panel = nil
    } catch { message = error.localizedDescription }
  }

  private var canAddField: Bool {
    let key = custom.clean
    return !key.isEmpty && !extraKeys.contains(key) && EntryField(rawValue: key) == nil
      && !EntryField.allCases.contains { $0.labels.chinese == key }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(L("新建单词", "New Word")).font(
          .title3.bold())
        Spacer()
        SheetActions(
          confirmTitle: L("保存", "Save"),
          disabled: entry.word.clean.isEmpty || entry.book.clean.isEmpty,
          shortcut: KeyboardShortcut("s"), cancel: { store.panel = nil }, confirm: save)
      }.padding()
      if !message.isEmpty { Text(message).foregroundStyle(.orange) }
      Form {
        Section {
          HStack {
            TextField(L("单词或短语", "Word or phrase"), text: input(EntryField.word.rawValue))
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
              ForEach(store.books, id: \.self) { b in Button(b) { entry.book = b } }
            }
            .fixedSize()
          }
          TextField(L("分组", "Chapter"), text: input(EntryField.group.rawValue))
          Toggle(
            L("收藏", "Bookmark"),
            isOn: Binding(get: { entry.starred }, set: { entry[.star] = $0 ? "1" : "0" }))
        }
        Section(L("释义", "Definition")) {
          ForEach([EntryField.ipa, .pos, .meaning, .definition]) { field in
            TextField(field.title, text: input(field.rawValue), axis: .vertical).lineLimit(1...6)
          }
        }
        Section(L("语境", "Context")) {
          ForEach([EntryField.example, .translation, .scene, .source, .note, .tags]) { field in
            TextField(field.title, text: input(field.rawValue), axis: .vertical).lineLimit(1...6)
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
            }.disabled(!canAddField)
          }
        }
      }.formStyle(.grouped)
    }.frame(width: 550, height: 560).onAppear { extraKeys = entry.extra }
  }
}
