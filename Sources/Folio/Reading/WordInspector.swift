import SwiftUI

struct WordInspector: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  let article: ReadingArticle
  let mark: ReadingMark
  let goBack: () -> Void
  let finish: () -> Void
  @LocalState private var confirming = false
  @LocalState private var editing = false
  private var entry: Entry? { mark.entryID.flatMap(store.entry) }
  private var surface: String { article.string(mark.range) }
  private var term: String { entry?.word ?? surface }
  private var source: NotebookExcerpt { article.excerpt(for: mark, entry: entry) }

  private var controls: some View {
    ControlBar {
      if entry != nil {
        IconAction(symbol: "text.viewfinder", title: L("回到原句", "Show in text"), action: goBack)
          .foregroundStyle(accent).controlSurface()
      } else {
        IconAction(symbol: "plus", title: L("划线并加入词书", "Highlight and add to book")) {
          do {
            try store.highlight(in: article.id, mark: mark)
            finish()
          } catch { store.error = error.localizedDescription }
        }.foregroundStyle(accent).controlSurface().accessibilityIdentifier("reading.add")
      }
      Spacer(minLength: 0)
      ColumnTools(anchor: .trailing) {
        ToolGroup {
          IconAction(symbol: "doc.on.doc", title: L("复制", "Copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(term, forType: .string)
          }
          if let entry {
            BookmarkControl(entry: entry)
            ToolMenu(symbol: "ellipsis", title: L("更多操作", "More actions")) {
              Button(L("编辑词头与释义…", "Edit word and meaning…")) { editing = true }
              Divider()
              Button(L("取消这处划线…", "Remove highlight…"), role: .destructive) { confirming = true }
            }
          } else {
            IconAction(symbol: "xmark", title: L("关闭查词", "Close lookup"), action: finish)
          }
        }
        NotebookAction(word: term, source: source)
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      controls
      WordDetail(word: term, layout: .inspector, showsHeadword: false) {
        VStack(alignment: .leading, spacing: 10) {
          if entry != nil {
            Label(
              term != surface ? surface : article.title,
              systemImage: term != surface ? "text.quote" : "book.closed"
            )
            .font(.callout.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
          }
          Headword(term, size: .compact)
          HStack(spacing: 12) {
            PronunciationRow(word: term, ipa: entry?[.ipa] ?? "", size: .compact)
            Spacer()
            if entry == nil { PersonalStars(word: term, source: source).fixedSize() }
          }
        }
        let saved = store.library.notebook?[term.normal]?.saved(source)
        if saved == nil, let entry, !entry[.meaning].isEmpty || !entry[.definition].isEmpty {
          ContextMeaning(entry: entry, compact: true).textSelection(.enabled)
        }
        if let entry {
          let original =
            !article.path.isEmpty && entry[Entry.sourcePathKey] == article.path
            && entry[.example].contains("**" + surface + "**")
          let scene = article.scene(at: mark.range.location)
          Passage(
            source: saved?.source ?? (scene.isEmpty ? article.title : scene),
            example: saved?.example ?? (original ? entry[.example] : source.example),
            translation: saved?.translation ?? source.translation, compact: true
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
        if let saved {
          NotebookFields(word: term, source: saved, showExample: entry == nil)
        } else if let entry {
          NoteSection(entry: entry).id(entry.id)
        } else if !source.translation.isEmpty {
          Passage(
            source: L("原句译文", "Translation"), example: "",
            translation: source.translation, compact: true
          ) {}
        }
        if entry != nil {
          HStack {
            Text(L("个人星级", "My rating")).font(.callout).foregroundStyle(.secondary)
            Spacer()
            PersonalStars(word: term, source: source).fixedSize()
          }
        }
      }
    }
    .sheet(isPresented: $editing) {
      if let entry { ReadingEdit(entry: entry).environmentObject(store) }
    }
    .alert(L("取消这处划线？", "Remove this highlight?"), isPresented: $confirming) {
      Button(L("取消划线", "Remove highlight"), role: .destructive) {
        do { try store.unmark(in: article.id, mark: mark) } catch {
          store.error = error.localizedDescription
        }
      }
      Button(L("返回", "Cancel"), role: .cancel) {}
    } message: {
      Text(L("词书中的词条、笔记和复习进度都会保留。", "The entry, notes and review history stay in the book."))
    }
  }
}

private struct ReadingEdit: View {
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  @LocalState var entry: Entry
  @LocalState private var message = ""
  private let editable: [EntryField] = [.word, .meaning, .definition]

  private func save() {
    guard var current = store.entry(entry.id) else { return }
    for field in editable { current[field] = entry[field].clean }
    do {
      try store.put(current)
      dismiss()
    } catch { message = error.localizedDescription }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("编辑词条", "Edit entry")).font(.title3.bold())
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
        ForEach(editable) { field in
          GridRow {
            Text(field.title).foregroundStyle(.secondary)
            TextField(
              "", text: Binding(get: { entry[field] }, set: { entry[field] = $0 }),
              axis: .vertical
            )
            .lineLimit(1...5).accessibilityLabel(field.title)
          }
        }
      }
      if !message.isEmpty { Text(message).foregroundStyle(.red) }
      SheetActions(
        confirmTitle: L("保存", "Save"), disabled: entry.word.clean.isEmpty,
        cancel: { dismiss() }, confirm: save
      ).frame(maxWidth: .infinity, alignment: .trailing)
    }.frame(width: 390).padding(24)
  }
}
