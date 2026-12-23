import SwiftUI

/// The binding writes just this occurrence. Re-resolve by location for every
/// edit so a second field or a simultaneous rating change cannot be overwritten.
struct NotebookFields: View {
  @EnvironmentObject private var s: Store
  let word: String
  let source: NotebookExcerpt
  var link = false
  var showExample = true

  private func input(_ key: WritableKeyPath<NotebookExcerpt, String>) -> Binding<String> {
    Binding(
      get: {
        let current = s.library.notebook?[word.normal]?.saved(source) ?? source
        return current[keyPath: key]
      }, set: { s.setExcerpt(word, source: source, key: key, text: $0) })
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
      if showExample && !source.example.isEmpty {
        VStack(alignment: .leading, spacing: 9) {
          HStack {
            Label(source.source, systemImage: "quote.opening").lineLimit(2).foregroundStyle(
              .secondary)
            Spacer(minLength: 0)
            if link, let id = source.articleID, s.article(id) != nil {
              Button {
                s.readExcerpt(source)
              } label: {
                Image(systemName: "text.viewfinder")
              }.buttonStyle(.plain).foregroundStyle(accent).help(L("回到原句", "Show in text"))
            }
          }.font(.callout.weight(.medium))
          SpokenExample(text: source.example, compact: true)
          if !source.translation.isEmpty {
            Text(source.translation).foregroundStyle(.secondary).lineSpacing(4)
          }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
          .background(accent.opacity(0.085), in: .rect(cornerRadius: 16)).textSelection(.enabled)
      }
      field(
        L("本句释义", "In this context"), L("添加本句释义…", "Add a meaning…"), "text.quote", \.meaning,
        "notebook.meaning")
      field(
        L("单词本笔记", "Notebook notes"), L("添加笔记…", "Add a note…"), "note.text", \.note,
        "notebook.note")
    }
  }
}
