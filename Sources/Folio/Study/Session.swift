import FSRS
import SwiftUI

struct Session: View {
  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  @Environment(\.accessibilityReduceMotion) private var reduced
  @LocalState private var message = ""
  // Snapshot the visible face for the brief return to the library.
  let entry: Entry
  let position: Int
  let revealed: Bool

  private func handleKey(_ event: NSEvent) -> Bool {
    guard store.isShowingStudy, store.current != nil, store.panel == nil, store.error == nil,
      store.pendingRemoval == nil
    else { return false }
    // The incoming scroll view may not have a focused child yet. Route
    // Escape through the same window handler as Reveal, including mid-turn.
    if event.keyCode == 53,
      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
    {
      if !event.isARepeat { goBack() }
      return true
    }
    guard let key = KeyboardShortcut(event: event) else { return false }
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

  private func goBack() {
    if store.revealed { store.hideAnswer() } else { store.browse() }
  }

  var body: some View {
    VStack(spacing: 0) {
      controls(entry)
      StudyDeck(entry: entry, position: position, revealed: revealed)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .prefetchDictionary(entry.word)
      if !message.isEmpty { Text(message).foregroundStyle(.red) }
      actions(revealed: revealed)
        .glassGroup().padding(.horizontal, 24).padding(.vertical, 25)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { BenchPaper() }
    .background { WindowKeyHandler(handle: handleKey) }
    .onChange(of: position) { store.voicePlayer.stop() }
    .onDisappear { store.voicePlayer.stop() }
    .onExitCommand(perform: goBack)
  }

  private func controls(_ entry: Entry) -> some View {
    let undoTitle = L("撤销上一次作答", "Undo Last Answer")
    return ControlBar(avoidsWindowButtons: true) {
      LabeledAction(symbol: "chevron.left", title: L("资料库", "Library")) {
        store.browse()
      }.help(ShortcutAction.library.title)
      if !revealed, let point = store.preferredOrigin(entry) {
        LabeledAction(symbol: "text.viewfinder", title: L("回到原句", "Show in article"), role: .accent)
        {
          store.openReading(point)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .leading)))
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
    }.animation(Motion.selection.animation(reduced: reduced), value: revealed)
  }

  // The primary control keeps its identity and contracts toward the right,
  // leaving room for the secondary choice. The footer stays the same height.
  private func actions(revealed: Bool) -> some View {
    HStack(spacing: 12) {
      if revealed {
        Button(ShortcutAction.missed.title) { perform(.missed) }
          .buttonStyle(RecallButtonStyle(remembered: false))
          .transition(.scale(scale: 0.76, anchor: .trailing).combined(with: .opacity))
      }
      Button {
        perform(revealed ? .known : .reveal)
      } label: {
        if revealed {
          RecallLabel(remembered: true) { Text(ShortcutAction.known.title) }
        } else {
          Text(ShortcutAction.reveal.title).font(.system(size: 17, weight: .semibold))
            .frame(width: 214, height: 48)
        }
      }.buttonStyle(ActionStyle())
    }
    .frame(height: 48)
    .animation(Motion.Response.disclosure.animation(reduced: reduced), value: revealed)
  }
}

struct StudyFace: View {
  @EnvironmentObject private var settings: AppSettings
  let entry: Entry
  let title: StudyTitle
  let revealed: Bool

  var body: some View {
    if revealed {
      HStack(alignment: .top, spacing: 0) {
        ScrollView {
          Page(entry: entry, studyTitle: title).padding(.horizontal, 34).padding(.vertical, 12)
        }
        .scrollClipDisabled()
        .frame(maxWidth: .infinity)
        Divider()
      }
    } else {
      front
    }
  }

  private var front: some View {
    GeometryReader { geo in
      ScrollView {
        VStack(spacing: 0) {
          Spacer(minLength: 20)
          if !entry[.group].isEmpty {
            Text(entry[.group]).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
              .padding(.bottom, 18)
          }
          StudyHeadword(entry: entry, title: title)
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

}

struct StudyDictionary: View {
  let word: String

  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        ReferencePane(word: word, scroll: scroll).padding(.horizontal, 28).padding(.vertical, 16)
      }.frame(maxWidth: .infinity)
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
