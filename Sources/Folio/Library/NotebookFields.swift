import SwiftUI

/// The binding writes just this occurrence. Re-resolve by location for every
/// edit so a second field or a simultaneous rating change cannot be overwritten.
struct NotebookFields: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  let word: String
  let source: NotebookExcerpt
  var link = false
  var showExample = true

  private func input(_ key: WritableKeyPath<NotebookExcerpt, String>) -> Binding<String> {
    Binding(
      get: {
        let current = store.library.notebook?[word.normal]?.saved(source) ?? source
        return current[keyPath: key]
      },
      set: {
        do { try store.setExcerpt(word, source: source, key: key, text: $0) } catch {
          store.error = error.localizedDescription
        }
      })
  }

  private func field(
    _ title: String, _ placeholder: String, _ icon: String,
    _ key: WritableKeyPath<NotebookExcerpt, String>, _ identifier: String
  ) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Label(title, systemImage: icon).font(.callout.weight(.semibold)).foregroundStyle(accent)
      TextField(placeholder, text: input(key), axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 15)).lineSpacing(4).lineLimit(1...)
        .accessibilityLabel(title).accessibilityIdentifier(identifier)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      if link, source.articleID == nil, let id = source.entryID, let entry = store.entry(id) {
        HStack {
          Label(
            [entry.book, entry[.group]].filter { !$0.isEmpty }.joined(separator: " · "),
            systemImage: "book.closed"
          ).lineLimit(1)
          Spacer()
          Button {
            store.editWord(entry)
          } label: {
            Label(L("编辑词条", "Edit entry"), systemImage: "pencil").foregroundStyle(accent)
          }.buttonStyle(.plain).fixedSize()
        }.font(.callout.weight(.medium)).foregroundStyle(.secondary)
        let phonetics = [entry[.ipa], entry[.pos]].filter { !$0.isEmpty }.joined(separator: "  ")
        if !phonetics.isEmpty {
          Text(phonetics).font(.system(size: 17)).foregroundStyle(.secondary)
        }
        if !entry[.definition].isEmpty {
          Text(entry[.definition]).font(.system(size: 16)).lineSpacing(4)
        }
      }
      if showExample && (!source.example.isEmpty || !source.translation.isEmpty) {
        Passage(
          source: source.source, example: source.example,
          translation: source.translation, compact: true
        ) {
          if link, let id = source.articleID, store.article(id) != nil {
            Button {
              store.readExcerpt(source)
            } label: {
              PassageReadLabel()
            }.help(L("回到原句", "Show in text"))
          }
        }
      }
      field(
        L("本句释义", "In this context"), L("添加本句释义…", "Add a meaning…"), "text.quote", \.meaning,
        "notebook.meaning")
      InlineNote(
        title: L("单词本笔记", "Notebook notes"), identifier: "notebook.note",
        text: input(\.note))
      if link, source.articleID == nil, let id = source.entryID, let entry = store.entry(id) {
        ExtraEntryFields(entry: entry)
      }
    }
  }
}
