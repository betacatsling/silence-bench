import SwiftUI

struct WordEditor: View {
  @EnvironmentObject private var store: Store
  @Environment(\.benchAccent) private var accent
  @Environment(\.wordColumns) private var columns
  @ObservedObject var draft: WordDraft
  @FocusState private var focus: Focus?

  private enum Focus: Hashable {
    case field(EntryField)
    case book
    case name(UUID)
    case value(UUID)
  }

  private func input(_ key: EntryField) -> Binding<String> {
    Binding(get: { draft.entry[key] }, set: { draft.entry[key] = $0 })
  }

  private func save() {
    do { try store.saveWordDraft(draft) } catch { draft.message = error.localizedDescription }
  }

  private var controls: some View {
    ControlBar {
      Button {
        let filled = Lexicon.fill(draft.entry)
        draft.message =
          filled == draft.entry
          ? L("没有可补全的字段。", "No additional information available.") : ""
        draft.entry = filled
      } label: {
        Label(L("补全释义", "Fill in"), systemImage: "wand.and.stars")
          .font(ControlMetrics.label).padding(.horizontal, 12).frame(
            height: ControlMetrics.compactHeight)
      }.buttonStyle(ToolActionStyle()).controlSurface().disabled(draft.entry.word.clean.isEmpty)
      Spacer(minLength: 0)
      SheetActions(
        confirmTitle: L("保存", "Save"), disabled: !draft.canSave, shortcut: KeyboardShortcut("s"),
        cancel: { store.dismissWordDraft(draft) }, confirm: save)
    }
  }

  private var heading: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: "book.closed")
        TextField(L("词书", "Book"), text: $draft.entry.book)
          .focused($focus, equals: .book).accessibilityIdentifier("word.book")
        if !store.books.isEmpty {
          Menu {
            ForEach(store.books, id: \.self) { book in
              Button(book) { draft.entry.book = book }
            }
          } label: {
            Image(systemName: "chevron.down.circle")
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          .accessibilityLabel(L("选择词书", "Choose book"))
        }
        Divider().frame(height: 14)
        Image(systemName: "folder")
        TextField(EntryField.group.title, text: input(.group))
          .focused($focus, equals: .field(.group)).accessibilityIdentifier("word.group")
      }.font(.callout.weight(.medium)).foregroundStyle(.secondary)

      TextField(L("单词或短语", "Word or phrase"), text: input(.word))
        .font(.system(size: Headword.Size.standard.rawValue, weight: .semibold, design: .serif))
        .focused($focus, equals: .field(.word)).accessibilityIdentifier("word.headword")
        .onSubmit { focus = .field(.meaning) }
      HStack(spacing: 14) {
        field(.ipa, size: 17)
        field(.pos, size: 17)
      }.foregroundStyle(.secondary)
    }
  }

  private func field(_ key: EntryField, size: CGFloat = 15, prompt: String? = nil) -> some View {
    TextField(prompt ?? key.title, text: input(key), axis: .vertical)
      .font(.system(size: size)).lineSpacing(4)
      .focused($focus, equals: .field(key))
      .accessibilityLabel(key.title).accessibilityIdentifier("word." + key.rawValue)
  }

  private func section<Content: View>(
    _ title: String, _ icon: String, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: icon).font(.callout.weight(.semibold)).foregroundStyle(accent)
      content()
    }
  }

  private var extraFields: some View {
    VStack(alignment: .leading, spacing: 14) {
      ForEach($draft.fields) { $item in
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            TextField(L("字段名称", "Field name"), text: $item.name)
              .focused($focus, equals: .name(item.id)).font(.callout.weight(.semibold))
              .onSubmit { focus = .value(item.id) }
            Button {
              draft.fields.removeAll { $0.id == item.id }
            } label: {
              Image(systemName: "minus.circle")
            }
            .buttonStyle(.plain).help(L("移除字段", "Remove field"))
          }.foregroundStyle(.secondary)
          TextField(L("字段内容", "Value"), text: $item.value, axis: .vertical)
            .focused($focus, equals: .value(item.id))
        }
      }
      if let error = draft.fieldError { Text(error).font(.callout).foregroundStyle(.red) }
      Button {
        let item = WordDraft.Field(name: "", value: "")
        draft.fields.append(item)
        focus = .name(item.id)
      } label: {
        Label(L("添加自定义字段", "Add custom field"), systemImage: "plus.circle")
          .font(.callout.weight(.medium)).foregroundStyle(accent)
      }.buttonStyle(.plain)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      controls
      if !draft.message.isEmpty { Text(draft.message).foregroundStyle(.orange).font(.callout) }
      TextColumn {
        ScrollView {
          VStack(alignment: .leading, spacing: 22) {
            heading
            section(EntryField.meaning.title, "text.quote") {
              field(.meaning, size: 19, prompt: L("添加释义…", "Add a meaning…"))
              field(.definition, size: 16).foregroundStyle(.secondary)
            }
            section(EntryField.note.title, "note.text") {
              field(.note, prompt: L("添加笔记…", "Add a note…"))
            }
            Divider()
            section(L("语境", "Context"), "quote.opening") {
              field(.example, size: 17).help(L("用 **单词** 标出强调部分", "Use **bold** for emphasis"))
              field(.translation)
              HStack(spacing: 14) {
                field(.scene)
                field(.source)
              }.foregroundStyle(.secondary)
            }
            section(EntryField.tags.title, "tag") {
              field(.tags, prompt: L("添加标签…", "Add tags…"))
            }
            extraFields
          }.textFieldStyle(.plain).font(.system(size: 15)).tint(accent)
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, ColumnLayout.detailPadding).padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        }
      }.environment(\.textColumnWidth, columns?.detail)
    }
    .task {
      await Task.yield()
      guard !Task.isCancelled else { return }
      if let key = draft.initialField, let field = draft.fields.first(where: { $0.name == key }) {
        focus = .value(field.id)
      } else {
        focus = .field(draft.initialField.flatMap(EntryField.init(rawValue:)) ?? .word)
      }
    }
    .onChange(of: draft.entry.word) { draft.message = "" }
  }
}

struct WordDraftRow: View {
  @EnvironmentObject private var store: Store
  @ObservedObject var draft: WordDraft

  var body: some View {
    let word = draft.entry.word.clean
    let meaning = draft.entry[.meaning].clean
    Button {
      store.showingNewWord = true
    } label: {
      WordListRow(
        word: word.isEmpty ? L("单词或短语", "Word or phrase") : word,
        selected: store.showingNewWord
      ) {
        Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
      } subtitle: {
        Text(meaning.isEmpty ? L("草稿", "Draft") : meaning)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).padding(.horizontal, 17).padding(.vertical, 4)
      .accessibilityIdentifier("word.draft")
  }
}
