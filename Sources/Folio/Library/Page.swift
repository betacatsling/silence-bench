import SwiftUI

struct Page: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  let entry: Entry
  var studying = false
  var original: URL? {
    SourceLinks.resolve(entry[Entry.sourcePathKey], book: entry.book)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      VStack(alignment: .leading, spacing: 12) {
        Label(entry[.group].isEmpty ? entry.book : entry[.group], systemImage: "book.closed")
          .font(.callout.weight(.medium)).foregroundStyle(.secondary)
        Headword(entry.word)
        PronunciationRow(word: entry.word, ipa: entry[.ipa])
      }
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
                Label(L("原文", "Read"), systemImage: "text.viewfinder").fixedSize()
              }.accessibilityIdentifier("folio.passage.read")
            } else {
              Menu(L("原文 \(points.count) 处", "Show in text · \(points.count)")) {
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
              }.fixedSize()
            }
          }
          if let original {
            Button {
              NSWorkspace.shared.open(original)
            } label: {
              Image(systemName: "arrow.up.forward.square").foregroundStyle(accent)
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
      if !studying {
        Divider()
        HStack {
          Image(systemName: "clock.arrow.circlepath")
          if let card = entry.card {
            Text(
              L(
                "已练习 \(card.reps) 次 · 下次复习 \(card.due.formatted(.dateTime.year().month().day().hour().minute().locale(settings.uiLocale)))",
                "Reviews: \(card.reps) · Next review \(card.due.formatted(.dateTime.year().month().day().hour().minute().locale(settings.uiLocale)))"
              ))
          } else {
            Text(L("新词 · 尚未学习", "New word · Not studied yet"))
          }
        }.foregroundStyle(.secondary).font(.callout)
      }
    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct ContextMeaning: View {
  @Environment(\.benchAccent) private var accent: Color
  let entry: Entry
  var compact = false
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
        Text(entry[.meaning]).font(.system(size: compact ? 17 : 19, weight: .medium))
      }
      if !entry[.definition].isEmpty {
        Text(entry[.definition]).font(.system(size: compact ? 15 : 16)).lineSpacing(4)
          .foregroundStyle(
            .secondary)
      }
    }
  }
}
