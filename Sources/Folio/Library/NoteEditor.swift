import SwiftUI

struct NoteSection: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  let entry: Entry
  @LocalState private var draft: String
  @LocalState private var saved: String
  @LocalState private var error = ""
  @LocalState private var outsideClick: Any?
  @FocusState private var editing: Bool

  init(entry: Entry) {
    self.entry = entry
    _draft = LocalState(initialValue: entry[.note])
    _saved = LocalState(initialValue: entry[.note])
  }

  private func save() {
    guard draft != saved else { return }
    do {
      try store.setNote(draft, for: entry.id)
      saved = draft.clean
      if !editing { draft = saved }
      error = ""
    } catch {
      self.error = error.localizedDescription
    }
  }

  // macOS leaves the insertion point active when clicking non-focusable text or empty space.
  private func observeClicks(_ active: Bool) {
    if let outsideClick {
      NSEvent.removeMonitor(outsideClick)
      self.outsideClick = nil
    }
    guard active else { return }
    outsideClick = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
      guard let window = event.window, window.isKeyWindow,
        let text = window.firstResponder as? NSTextView, text.isEditable,
        !text.visibleRect.contains(text.convert(event.locationInWindow, from: nil))
      else { return event }
      window.makeFirstResponder(nil)
      return event
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Button {
          editing = true
        } label: {
          Label(L("笔记", "Notes"), systemImage: "note.text")
            .foregroundStyle(editing ? accent : Color.secondary)
        }.buttonStyle(.plain)
        Spacer()
        if editing || !error.isEmpty {
          Button(L("完成", "Done")) {
            editing = false
            save()
          }.buttonStyle(.plain).foregroundStyle(accent).keyboardShortcut("s")
        }
      }.font(.callout.weight(.semibold))

      // The same native text view handles reading and writing. Let the page scroll
      // and size the paragraph from its contents, including a final empty line.
      ZStack(alignment: .topLeading) {
        Text(verbatim: draft + "\u{200B}")
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .hidden().accessibilityHidden(true)
        if draft.isEmpty && !editing {
          Text(L("添加笔记…", "Add a note…")).foregroundStyle(.tertiary)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .overlay {
        TextEditor(text: $draft)
          .scrollContentBackground(.hidden).scrollDisabled(true)
          .padding(.horizontal, -5)
          .focused($editing).onExitCommand { editing = false }
          .accessibilityLabel(L("笔记", "Notes")).accessibilityIdentifier("folio.note")
      }
      .font(.system(size: 15)).lineSpacing(5)
      if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red) }
    }
    .onChange(of: entry[.note]) { _, value in
      guard !editing, draft == saved else { return }
      draft = value
      saved = value
    }
    .onChange(of: store.reading?.articleID) { _, _ in
      if editing { editing = false }
    }
    .onChange(of: editing) {
      observeClicks(editing)
      if !editing { save() }
    }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
    ) { _ in
      if editing { save() }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) {
      _ in
      save()
    }
    .onDisappear {
      observeClicks(false)
      save()
    }
  }
}
