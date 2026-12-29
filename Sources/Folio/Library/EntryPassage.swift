import SwiftUI

struct PassageSelection: Equatable {
  let reading: Bool
  let entry: UUID?
  let mark: UUID?
  var notebookWord: String?
}

struct PassageOrigin {
  let article: ReadingArticle
  let mark: ReadingMark
  let previous: PassageSelection?

  func initialMode(for entry: UUID, reading: Bool) -> Bool {
    guard let previous, previous.entry == entry else { return reading }
    return previous.reading
  }
}

extension EnvironmentValues {
  @Entry var passageOrigin: PassageOrigin?
}

struct EntryPassage: View {
  @Environment(\.benchAccent) private var accent: Color
  @Environment(\.passageOrigin) private var origin
  @Environment(\.wordColumns) private var columns
  @Environment(\.readingColumn) private var reading
  @EnvironmentObject private var store: Store
  let entry: Entry
  let points: [ReadingPoint]
  var inspector = false

  private var original: URL? {
    SourceLinks.resolve(entry[Entry.sourcePathKey], book: entry.book)
  }

  @ViewBuilder var body: some View {
    if let columns, !entry[.example].isEmpty {
      let link = origin.flatMap { $0.mark.entryID == entry.id ? $0 : nil }
      let mode = link == nil ? inspector : reading
      // Resolve sources and notebook excerpts once for all layers.
      let vocabulary = page()
      let definition = link.map { lookup($0) }
      PassageTransition(
        columns: columns, reading: mode,
        initial: link?.initialMode(for: entry.id, reading: mode) ?? mode
      ) { isLookup in
        if isLookup, let definition { definition } else { vocabulary }
      }
    } else if inspector, let origin {
      lookup(origin)
    } else {
      page()
    }
  }

  private func page() -> some View {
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

  private func lookup(_ origin: PassageOrigin) -> some View {
    let article = origin.article
    let mark = origin.mark
    let surface = article.string(mark.range)
    let source = article.excerpt(for: mark, entry: entry)
    let saved = store.library.notebook?[entry.word.normal]?.saved(source)
    let original =
      !article.path.isEmpty && entry[Entry.sourcePathKey] == article.path
      && entry[.example].contains("**" + surface + "**")
    let scene = article.scene(at: mark.range.location)
    return Passage(
      source: saved?.source ?? (scene.isEmpty ? article.title : scene),
      example: saved?.example ?? (original ? entry[.example] : source.example),
      translation: saved?.translation ?? source.translation
    ) {
      Button {
        store.showVocabulary(article, selected: entry.id)
      } label: {
        Label(L("词汇", "Words"), systemImage: "list.bullet")
      }
      .help(L("在词汇列表中显示这个词", "Show this entry in the word list"))
      .accessibilityIdentifier("folio.passage.vocabulary")
    }
  }
}
