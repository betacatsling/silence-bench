import SwiftUI

struct Page: View {
  @EnvironmentObject private var store: Store
  let entry: Entry
  var studyTitle: StudyTitle?
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      EntryHeading(
        entry: entry, source: entry[.group].isEmpty ? entry.book : entry[.group],
        studyTitle: studyTitle)
      explanation
    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private var explanation: some View {
    if !entry[.meaning].isEmpty || !entry[.definition].isEmpty {
      ContextMeaning(entry: entry)
    }
    let points = store.origins(entry)
    if !entry[.example].isEmpty || !entry[.scene].isEmpty || !entry[.source].isEmpty
      || !entry[.translation].isEmpty || !points.isEmpty
    {
      EntryPassage(entry: entry, points: points)
    }
    if studyTitle == nil,
      let saved = store.library.notebook?[entry.word.normal]?.saved(store.notebookSource(entry))
    {
      NotebookFields(word: entry.word, source: saved, showExample: false)
    }
    NoteSection(entry: entry).id(entry.id)
    ExtraEntryFields(entry: entry, editable: studyTitle == nil)
  }
}

/// The same entry keeps its type and baselines when sliding between modes.
struct EntryHeading: View {
  let entry: Entry
  let source: String
  var symbol = "book.closed"
  var studyTitle: StudyTitle?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(source, systemImage: symbol)
        .font(.callout.weight(.medium)).foregroundStyle(.secondary).lineLimit(2).help(source)
      if let studyTitle {
        StudyHeadword(entry: entry, title: studyTitle, answer: true)
      } else {
        Headword(entry.word)
      }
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

struct ExtraEntryFields: View {
  @EnvironmentObject private var store: Store
  let entry: Entry
  var editable = true

  var body: some View {
    let tags = EntryField.tags.rawValue
    ForEach(([tags] + entry.customKeys).filter { !entry[$0].isEmpty }, id: \.self) { key in
      VStack(alignment: .leading, spacing: 8) {
        Label(key == tags ? EntryField.tags.title : key, systemImage: "tag")
          .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
        Text(entry[key]).font(.system(size: 15)).lineSpacing(5)
      }
      .simultaneousGesture(
        TapGesture(count: 2).onEnded {
          if editable { store.editWord(entry, focusing: key) }
        })
    }
  }
}
