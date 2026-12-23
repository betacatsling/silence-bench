import SwiftUI

struct WordInspector: View {
  @EnvironmentObject private var s: Store
  let article: ReadingArticle
  let mark: ReadingMark
  let goBack: () -> Void
  let finish: () -> Void
  @LocalState private var confirming = false
  @LocalState private var editing = false
  private var entry: Entry? { mark.entryID.flatMap(s.entry) }
  private var surface: String { article.string(mark.range) }
  private var term: String { entry?.word ?? surface }
  private var source: NotebookExcerpt { article.excerpt(for: mark, entry: entry) }

  private var controls: some View {
    HStack(spacing: 6) {
      if entry != nil {
        IconAction(symbol: "text.viewfinder", title: L("回到原句", "Show in text"), action: goBack)
          .foregroundStyle(accent).controlSurface()
      } else {
        IconAction(symbol: "plus", title: L("划线并加入词书", "Highlight and add to book")) {
          do {
            try s.highlight(in: article.id, mark: mark)
            finish()
          } catch { s.error = error.localizedDescription }
        }.foregroundStyle(accent).controlSurface().accessibilityIdentifier("reading.add")
      }
      Spacer(minLength: 0)
      HStack(spacing: 1) {
        IconAction(symbol: "doc.on.doc", title: L("复制", "Copy")) {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(term, forType: .string)
        }
        if let entry {
          BookmarkControl(entry: entry)
          Menu {
            Button(L("编辑词头与释义…", "Edit word and meaning…")) { editing = true }
            Divider()
            Button(L("取消这处划线…", "Remove highlight…"), role: .destructive) { confirming = true }
          } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .bold)).frame(
              width: 34, height: 34)
          }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        } else {
          IconAction(symbol: "xmark", title: L("关闭查词", "Close lookup"), action: finish)
        }
      }.padding(.horizontal, 4).controlSurface()
      NotebookAction(word: term, source: source)
    }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 18).frame(height: 54)
  }

  var body: some View {
    VStack(spacing: 0) {
      controls
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 21) {
            VStack(alignment: .leading, spacing: 10) {
              if entry != nil {
                Label(
                  term != surface ? surface : article.title,
                  systemImage: term != surface ? "text.quote" : "book.closed"
                )
                .font(.callout.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
              }
              Text(term).font(.system(size: 38, weight: .semibold, design: .serif))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
              HStack(spacing: 12) {
                if let entry, !entry["ipa"].isEmpty {
                  Text(entry["ipa"]).font(.system(size: 16)).foregroundStyle(.secondary).lineLimit(
                    1
                  ).minimumScaleFactor(0.75)
                }
                Pronunciation(text: term)
                Spacer()
                if entry == nil { PersonalStars(word: term, source: source).fixedSize() }
              }
            }
            let saved = s.library.notebook?[term.normal]?.saved(source)
            if let saved {
              NotebookFields(word: term, source: saved)
            } else if let entry {
              if !entry["meaning"].isEmpty || !entry["definition"].isEmpty {
                ContextMeaning(e: entry, compact: true).textSelection(.enabled)
              }
              let original =
                !article.path.isEmpty && entry["原文路径"] == article.path
                && entry["example"].contains("**" + surface + "**")
              VStack(alignment: .leading, spacing: 8) {
                let scene = article.scene(at: mark.range.location)
                Label(scene.isEmpty ? article.title : scene, systemImage: "quote.opening")
                  .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                SpokenExample(
                  text: original ? entry["example"] : article.example(for: mark), compact: true)
                if !source.translation.isEmpty {
                  Text(source.translation).foregroundStyle(.secondary).lineSpacing(4)
                }
              }.padding(17).frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.085), in: .rect(cornerRadius: 16)).textSelection(
                  .enabled)
              NoteSection(entry: entry).id(entry.id)
            } else if !source.translation.isEmpty {
              VStack(alignment: .leading, spacing: 6) {
                Label(L("原句译文", "Translation"), systemImage: "quote.opening").font(
                  .callout.weight(.medium)
                ).foregroundStyle(accent)
                Text(source.translation).font(.system(size: 15)).lineSpacing(4).textSelection(
                  .enabled)
              }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.075), in: .rect(cornerRadius: 14))
            }
            if entry != nil {
              HStack {
                Text(L("个人星级", "My rating")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                PersonalStars(word: term, source: source).fixedSize()
              }
            }
            Divider()
            ReferencePane(word: term, scroll: proxy, showsHeadword: false).id(term)
          }.padding(.horizontal, 26).padding(.vertical, 18).frame(
            maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .sheet(isPresented: $editing) {
      if let entry { ReadingEdit(entry: entry).environmentObject(s) }
    }
    .alert(L("取消这处划线？", "Remove this highlight?"), isPresented: $confirming) {
      Button(L("取消划线", "Remove highlight"), role: .destructive) {
        do { try s.unmark(in: article.id, mark: mark) } catch {
          s.error = error.localizedDescription
        }
      }
      Button(L("返回", "Cancel"), role: .cancel) {}
    } message: {
      Text(L("词书中的词条、笔记和复习进度都会保留。", "The entry, notes and review history stay in the book."))
    }
  }
}

private struct ReadingEdit: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) private var dismiss
  @LocalState var entry: Entry
  @LocalState private var message = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(L("编辑词条", "Edit entry")).font(.title3.bold())
      Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
        ForEach([0, 1, 9], id: \.self) { i in
          GridRow {
            Text(fieldTitle(i)).foregroundStyle(.secondary)
            TextField(
              "", text: Binding(get: { entry[fields[i]] }, set: { entry[fields[i]] = $0 }),
              axis: .vertical
            )
            .lineLimit(1...5).accessibilityLabel(fieldTitle(i))
          }
        }
      }
      if !message.isEmpty { Text(message).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button(L("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(L("保存", "Save")) {
          guard var current = s.entry(entry.id) else { return }
          for key in ["word", "meaning", "definition"] { current[key] = entry[key].clean }
          do {
            try s.put(current)
            dismiss()
          } catch { message = error.localizedDescription }
        }.keyboardShortcut(.defaultAction).disabled(entry.word.clean.isEmpty)
      }
    }.frame(width: 390).padding(24)
  }
}
