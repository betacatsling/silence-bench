import SwiftUI

struct Page: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  let entry: Entry
  var studying = false
  var original: URL? {
    SourceLinks.resolve(entry[Entry.sourcePathKey], book: entry.book)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      EntryHeading(entry: entry, source: entry[.group].isEmpty ? entry.book : entry[.group])
      if !entry[.meaning].isEmpty || !entry[.definition].isEmpty {
        ContextMeaning(entry: entry)
      }
      let points = store.origins(entry)
      if !entry[.example].isEmpty || !entry[.scene].isEmpty || !entry[.source].isEmpty
        || !entry[.translation].isEmpty || !points.isEmpty
      {
        Passage(
          source: [entry[.source], entry[.scene]].filter { !$0.isEmpty }.joined(separator: "  ›  "),
          example: entry[.example], translation: entry[.translation]
        ) {
          if !points.isEmpty {
            if points.count == 1, let point = points.first {
              Button {
                store.openReading(point)
              } label: {
                PassageReadLabel()
              }.help(L("在原文中查看", "Show in text")).accessibilityIdentifier("folio.passage.read")
            } else {
              let title = L("原文 \(points.count) 处", "Show in text · \(points.count)")
              Menu {
                ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                  if let article = store.article(point.articleID),
                    let mark = article.marks.first(where: { $0.id == point.markID })
                  {
                    Button(
                      "\(index+1) · \(article.title)  \(article.scene(at:mark.range.location))"
                    ) {
                      store.openReading(point)
                    }
                  }
                }
              } label: {
                HStack(spacing: 2) {
                  PassageReadLabel()
                  Text(verbatim: String(points.count))
                }
              }.fixedSize().help(title).accessibilityLabel(title)
            }
          }
          if let original {
            Button {
              NSWorkspace.shared.open(original)
            } label: {
              Image(systemName: "arrow.up.forward.square").foregroundStyle(accent)
                .frame(width: 24, height: 24).contentShape(Rectangle())
                .accessibilityLabel(L("打开原文", "Open source"))
            }.buttonStyle(.plain).help(L("打开原文", "Open source"))
          }
        }
      }
      if !studying,
        let saved = store.library.notebook?[entry.word.normal]?.saved(store.notebookSource(entry))
      {
        NotebookFields(word: entry.word, source: saved, showExample: false)
      }
      NoteSection(entry: entry).id(entry.id)
      ForEach(
        ([EntryField.tags.rawValue] + entry.extra).filter {
          !entry[$0].isEmpty && $0 != Entry.sourcePathKey
        },
        id: \.self
      ) { k in
        VStack(alignment: .leading, spacing: 8) {
          Label(k == EntryField.tags.rawValue ? EntryField.tags.title : k, systemImage: "tag")
            .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
          Text(entry[k]).font(.system(size: 15)).lineSpacing(5)
        }
      }
    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The same entry keeps its type and baselines when sliding between modes.
struct EntryHeading: View {
  let entry: Entry
  let source: String
  var symbol = "book.closed"

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(source, systemImage: symbol)
        .font(.callout.weight(.medium)).foregroundStyle(.secondary).lineLimit(2).help(source)
      Headword(entry.word)
      PronunciationRow(word: entry.word, ipa: entry[.ipa])
    }
  }
}

struct ContextMeaning: View {
  @Environment(\.benchAccent) private var accent: Color
  let entry: Entry
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Label(
        entry[.example].isEmpty ? L("词书释义", "Book definition") : L("本句释义", "In this context"),
        systemImage: "text.quote"
      ).font(.headline)
        .foregroundStyle(accent)
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        if !entry[.pos].isEmpty {
          Text(entry[.pos]).italic().foregroundStyle(accent).font(
            .system(size: 17, design: .serif))
        }
        Text(entry[.meaning]).font(.system(size: 19, weight: .medium))
      }
      if !entry[.definition].isEmpty {
        Text(entry[.definition]).font(.system(size: 16)).lineSpacing(4)
          .foregroundStyle(
            .secondary)
      }
    }
  }
}
