import FSRS
import SwiftUI

struct Session: View {
  @EnvironmentObject var s: Store
  @AppStorage("showExample") var showExample = true
  @LocalState private var message = ""

  private func handleKey(_ event: NSEvent) -> Bool {
    guard s.studying, s.current != nil, s.panel == nil, s.error == nil,
      s.removing == nil, s.removingBook == nil, s.removingNotebookWord == nil,
      let key = KeyboardShortcut(event: event)
    else { return false }
    if key == KeyboardShortcut("z"), s.canUndoAnswer {
      if !event.isARepeat { undo() }
      return true
    }
    guard let action = s.shortcuts.studyAction(for: key, revealed: s.revealed) else {
      // Don't let a held review key act on a scroll view after the card changes.
      return ShortcutAction.review.contains { s.shortcuts[$0] == key }
    }
    if !event.isARepeat { perform(action) }
    return true
  }

  private func perform(_ action: ShortcutAction) {
    switch action {
    case .reveal: s.reveal()
    case .missed: rate(.again)
    case .known: rate(.good)
    default: s.performWordAction(action)
    }
  }

  private func rate(_ grade: Rating) {
    do {
      try s.answer(grade)
      message = ""
    } catch { message = error.localizedDescription }
  }

  private func undo() {
    do {
      try s.undoAnswer()
      message = ""
    } catch { message = error.localizedDescription }
  }

  var body: some View {
    VStack(spacing: 0) {
      if let e = s.current {
        controls(e)
        Group {
          if s.revealed { back(e) } else { front(e) }
        }.id(s.position).frame(maxWidth: .infinity, maxHeight: .infinity)
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
        actions.padding(.horizontal, 24).padding(.vertical, 25)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(nsColor: .textBackgroundColor))
    .background { WindowKeyHandler(handle: handleKey) }
    .onChange(of: s.position) { s.voicePlayer.stop() }
    .onDisappear { s.voicePlayer.stop() }
    .onExitCommand { if s.revealed { s.hideAnswer() } else { s.browse() } }
  }

  private func controls(_ e: Entry) -> some View {
    let undoTitle = L("撤销上一次作答", "Undo Last Answer")
    return HStack(spacing: 8) {
      Button {
        s.browse()
      } label: {
        Label(L("资料库", "Library"), systemImage: "chevron.left")
          .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
          .frame(height: 32).contentShape(Rectangle())
      }.buttonStyle(.plain).help(ShortcutAction.library.title)
      if !s.revealed, let point = s.origins(e).first {
        Button {
          s.reading = point
        } label: {
          Label(L("回到原句", "Show in article"), systemImage: "text.viewfinder")
        }.buttonStyle(.plain).foregroundStyle(accent)
      }
      Spacer()
      if s.indexing { ProgressView().controlSize(.small) }
      HStack(spacing: 4) {
        Button(action: undo) {
          Image(systemName: "arrow.uturn.backward").font(.system(size: 15, weight: .medium))
            .frame(width: 32, height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary)
          .disabled(!s.canUndoAnswer)
          .help(undoTitle).accessibilityLabel(undoTitle)
        Menu {
          BookOptions()
        } label: {
          Image(systemName: "book.closed").font(.system(size: 15, weight: .medium))
            .foregroundStyle(.secondary).frame(width: 30, height: 32)
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
          .help(s.studyTitle).accessibilityLabel(L("切换词书", "Switch Book"))
        if s.practice == nil { BookmarkControl(entry: e) }
      }.padding(.horizontal, 5).padding(.vertical, 1).controlSurface()
    }.padding(.leading, 92).padding(.trailing, 20)
      .frame(height: 58)
      .overlay {
        if s.practice == nil {
          let progress = s.progress(e.book)
          Button {
            s.panel = .progress(e.book)
          } label: {
            VStack(spacing: 5) {
              HStack(spacing: 8) {
                Text(e.book).font(.callout.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                Text(progress.studiedLabel).font(.caption).monospacedDigit().fixedSize()
              }.foregroundStyle(.secondary)
              StudyTrack(progress: progress, height: 3)
            }.frame(maxWidth: 240).padding(.vertical, 5).contentShape(Rectangle())
          }.buttonStyle(.plain).help(L("查看学习进度", "Show study progress"))
        }
      }
  }

  func front(_ e: Entry) -> some View {
    GeometryReader { geo in
      ScrollView {
        VStack(spacing: 0) {
          Spacer(minLength: 20)
          if !e["group"].isEmpty {
            Text(e["group"]).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
              .padding(.bottom, 18)
          }
          Text(e.word).font(.system(size: 66, weight: .semibold, design: .serif))
            .minimumScaleFactor(0.55).multilineTextAlignment(.center).textSelection(.enabled)
          HStack(spacing: 12) {
            if !e["ipa"].isEmpty {
              Text(e["ipa"]).font(.system(size: 21)).foregroundStyle(.secondary)
            }
            Pronunciation(text: e.word)
          }.padding(.top, 12)
          if showExample && !e["example"].isEmpty {
            Spacer().frame(height: 44)
            SpokenExample(text: e["example"], centered: true)
            let source = [e["source"], e["scene"]].filter { !$0.isEmpty }.joined(separator: "  ›  ")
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
  @ViewBuilder func back(_ e: Entry) -> some View {
    if s.practice != nil && e.book.isEmpty {
      ScrollViewReader { scroll in
        ScrollView {
          ReferencePane(word: e.word, scroll: scroll).padding(28).frame(maxWidth: 720)
        }
      }.frame(maxWidth: .infinity)
    } else {
      HStack(alignment: .top, spacing: 0) {
        ScrollView {
          Page(e: e, studying: true).padding(.horizontal, 34).padding(.vertical, 12)
        }.frame(maxWidth: .infinity)
        Divider()
        ScrollViewReader { scroll in
          ScrollView {
            ReferencePane(word: e.word, scroll: scroll).padding(.horizontal, 28).padding(
              .vertical, 16)
          }.frame(maxWidth: .infinity)
        }
      }.frame(maxWidth: 1360)
    }
  }
  @ViewBuilder private var actions: some View {
    if !s.revealed {
      Button {
        perform(.reveal)
      } label: {
        Text(ShortcutAction.reveal.title).font(.system(size: 17, weight: .semibold)).frame(
          width: 214, height: 48)
      }.buttonStyle(PrimaryActionStyle())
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
  @EnvironmentObject var s: Store
  var body: some View {
    Section(L("切换词书", "Switch Book")) {
      ForEach(s.books, id: \.self) { b in
        Button {
          s.openBook(b)
        } label: {
          if s.scope == .book(b) { Label(b, systemImage: "checkmark") } else { Text(b) }
        }
      }
    }
    if let b = s.scope?.book, let groups = s.groups[b] {
      Menu(L("按篇章学习", "Study a chapter")) {
        ForEach(groups, id: \.self) { g in Button(g) { s.openBook(b, group: g) } }
      }
    }
    Divider()
    Button(L("添加内置词书…", "Add a built-in book…")) { s.panel = .catalog }
    Button(L("导入自己的词书…", "Import a book…")) { s.choose() }
  }
}
