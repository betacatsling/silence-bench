import FSRS
import SwiftUI

struct Session: View {
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  @LocalState private var message = ""

  private func handleKey(_ event: NSEvent) -> Bool {
    guard store.isShowingStudy, store.current != nil, store.panel == nil, store.error == nil,
      store.pendingRemoval == nil,
      let key = KeyboardShortcut(event: event)
    else { return false }
    if key == KeyboardShortcut("z"), store.canUndoAnswer {
      if !event.isARepeat { undo() }
      return true
    }
    guard let action = settings.shortcuts.studyAction(for: key, revealed: store.revealed) else {
      // Don't let a held review key act on a scroll view after the card changes.
      return ShortcutAction.review.contains { settings.shortcuts[$0] == key }
    }
    if !event.isARepeat { perform(action) }
    return true
  }

  private func perform(_ action: ShortcutAction) {
    switch action {
    case .reveal: store.reveal()
    case .missed: rate(.again)
    case .known: rate(.good)
    default: store.performWordAction(action)
    }
  }

  private func rate(_ grade: Rating) {
    do {
      try store.answer(grade)
      message = ""
    } catch { message = error.localizedDescription }
  }

  private func undo() {
    do {
      try store.undoAnswer()
      message = ""
    } catch { message = error.localizedDescription }
  }

  var body: some View {
    VStack(spacing: 0) {
      if let entry = store.current {
        controls(entry)
        Group {
          if store.revealed { back(entry) } else { front(entry) }
        }.id(store.position).frame(maxWidth: .infinity, maxHeight: .infinity)
          .prefetchDictionary(entry.word)
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
        actions.glassGroup().padding(.horizontal, 24).padding(.vertical, 25)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { BenchPaper() }
    .background { WindowKeyHandler(handle: handleKey) }
    .onChange(of: store.position) { store.voicePlayer.stop() }
    .onDisappear { store.voicePlayer.stop() }
    .onExitCommand { if store.revealed { store.hideAnswer() } else { store.browse() } }
  }

  private func controls(_ entry: Entry) -> some View {
    let undoTitle = L("撤销上一次作答", "Undo Last Answer")
    return ControlBar(avoidsWindowButtons: true) {
      LabeledAction(symbol: "chevron.left", title: L("资料库", "Library")) {
        store.browse()
      }.help(ShortcutAction.library.title)
      if !store.revealed, let point = store.preferredOrigin(entry) {
        LabeledAction(symbol: "text.viewfinder", title: L("回到原句", "Show in article"), role: .accent)
        {
          store.openReading(point)
        }
      }
      Spacer()
      if store.indexing { ProgressView().controlSize(.small) }
      ToolGroup {
        IconAction(symbol: "arrow.uturn.backward", title: undoTitle, action: undo)
          .disabled(!store.canUndoAnswer)
        ToolMenu(symbol: "book.closed", title: L("切换词书", "Switch Book")) {
          BookOptions()
        }.help(store.studyTitle)
      }
      NotebookAction(word: entry.word, source: store.notebookSource(entry))
    }
  }

  func front(_ entry: Entry) -> some View {
    GeometryReader { geo in
      ScrollView {
        VStack(spacing: 0) {
          Spacer(minLength: 20)
          if !entry[.group].isEmpty {
            Text(entry[.group]).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
              .padding(.bottom, 18)
          }
          Headword(entry.word, size: .study).multilineTextAlignment(.center)
          PronunciationRow(word: entry.word, ipa: entry[.ipa], size: .study).padding(.top, 12)
          if settings.showExample && !entry[.example].isEmpty {
            Spacer().frame(height: 44)
            SpokenExample(text: entry[.example])
            let source = [entry[.source], entry[.scene]].filter { !$0.isEmpty }.joined(
              separator: "  ›  ")
            if !source.isEmpty {
              Text(source).font(.system(size: 14)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).padding(.top, 16)
            }
          }
          Spacer(minLength: 30)
        }.frame(maxWidth: 770, minHeight: geo.size.height).padding(.horizontal, 32).frame(
          maxWidth: .infinity)
      }
    }
  }
  func back(_ entry: Entry) -> some View {
    HStack(alignment: .top, spacing: 0) {
      ScrollView {
        Page(entry: entry, studying: true).padding(.horizontal, 34).padding(.vertical, 12)
      }.frame(maxWidth: .infinity)
      Divider()
      ScrollViewReader { scroll in
        ScrollView {
          ReferencePane(word: entry.word, scroll: scroll).padding(.horizontal, 28).padding(
            .vertical, 16)
        }.frame(maxWidth: .infinity)
      }
    }.frame(maxWidth: 1360)
  }
  @ViewBuilder private var actions: some View {
    if !store.revealed {
      Button {
        perform(.reveal)
      } label: {
        Text(ShortcutAction.reveal.title).font(.system(size: 17, weight: .semibold)).frame(
          width: 214, height: 48)
      }.buttonStyle(ActionStyle())
    } else {
      HStack(spacing: 12) {
        ForEach([ShortcutAction.missed, .known], id: \.self) { action in
          Button(action.title) { perform(action) }
            .buttonStyle(RecallButtonStyle(remembered: action == .known))
        }
      }
    }
  }
}

struct BookOptions: View {
  @EnvironmentObject private var store: Store
  var body: some View {
    Section(L("切换词书", "Switch Book")) {
      ForEach(store.books, id: \.self) { book in
        Button {
          store.openBook(book)
        } label: {
          if store.scope == .book(book) {
            Label(book, systemImage: "checkmark")
          } else {
            Text(book)
          }
        }
      }
    }
    if let book = store.scope.book, let groups = store.groups[book] {
      Menu(L("按篇章学习", "Study a chapter")) {
        ForEach(groups, id: \.self) { group in Button(group) { store.openBook(book, group: group) }
        }
      }
    }
    Divider()
    Button(L("添加内置词书…", "Add a built-in book…")) { store.panel = .catalog }
    Button(L("导入自己的词书…", "Import a book…")) { store.choose() }
  }
}
