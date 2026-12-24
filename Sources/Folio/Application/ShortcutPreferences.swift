import SwiftUI

struct ShortcutPreferences: View {
  @EnvironmentObject private var store: Store
  @LocalState private var recording: ShortcutAction?
  @LocalState private var warning: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      List {
        section(L("复习", "Review"), ShortcutAction.review)
        section(L("单词", "Word"), ShortcutAction.word)
        section(L("资料库", "Library"), ShortcutAction.navigation)
      }
      .listStyle(.inset)
      .clipShape(RoundedRectangle(cornerRadius: 10))

      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          if let warning {
            Text(warning).foregroundStyle(.red)
          } else if let recording {
            Text(L("正在设置「\(recording.title)」", "Recording “\(recording.title)”"))
          } else {
            Text(L("点击右侧按键即可修改。", "Click a shortcut to change it."))
          }
          Text(hint).foregroundStyle(.secondary)
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        if recording != nil {
          Button(L("取消", "Cancel")) { finish() }
        } else {
          Button(L("全部恢复默认", "Restore Defaults")) { store.shortcuts = Shortcuts() }
            .disabled(!store.shortcuts.customized)
        }
      }.buttonStyle(ActionStyle(prominent: false, compact: true)).frame(minHeight: 40)
    }
    .padding(20)
    .background {
      if recording != nil { WindowKeyHandler(handle: record) }
    }
    .onDisappear { finish() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
      finish()
    }
  }

  private var hint: String {
    if let recording {
      return ShortcutAction.navigation.contains(recording)
        ? L("按 ⌘ 组合键。Esc 取消，⌫ 清除。", "Use ⌘ with a key. Esc cancels, ⌫ clears.")
        : L("按下新快捷键。Esc 取消，⌫ 清除。", "Press a shortcut. Esc cancels, ⌫ clears.")
    }
    return L("不含 ⌘ 的快捷键仅在学习时生效。", "Shortcuts without ⌘ work only during study.")
  }

  private func section(_ title: String, _ actions: [ShortcutAction]) -> some View {
    Section(title) {
      ForEach(actions, id: \.self) { action in
        let active = recording == action
        let key = store.shortcuts[action]
        let name = key?.displayName ?? L("无", "None")
        HStack(spacing: 8) {
          Text(action.title)
          Spacer()
          Button {
            warning = nil
            recording = active ? nil : action
          } label: {
            Text(active ? L("请按键…", "Press keys…") : name)
              .font(.system(size: 13, weight: .medium))
              .foregroundStyle(
                active ? Color.accentColor : key == nil ? Color.secondary : Color.primary
              )
              .frame(minWidth: 90, minHeight: 26)
              .background(
                active ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 7)
              )
              .overlay {
                RoundedRectangle(cornerRadius: 7)
                  .stroke(
                    active ? Color.accentColor : Color.primary.opacity(0.12),
                    lineWidth: active ? 1.5 : 1)
              }
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .accessibilityLabel(action.title)
            .accessibilityValue(active ? L("请按键", "Press keys") : name)
            .accessibilityIdentifier("folio.shortcut." + action.rawValue)
          Button {
            assign(action.defaultKey, to: action)
          } label: {
            Image(systemName: "arrow.counterclockwise").frame(width: 22, height: 24)
              .contentShape(Rectangle())
          }.buttonStyle(.borderless)
            .help(L("恢复默认", "Reset") + " " + action.defaultKey.displayName)
            .accessibilityLabel(L("恢复默认", "Reset") + " " + action.title)
            .disabled(key == action.defaultKey)
            .opacity(key == action.defaultKey ? 0 : 1)
        }.padding(.vertical, 2).accessibilityElement(children: .contain)
      }
    }
  }

  private func finish() {
    recording = nil
    warning = nil
  }

  private func assign(_ key: KeyboardShortcut?, to action: ShortcutAction) {
    do {
      try store.shortcuts.assign(key, to: action)
      finish()
    } catch {
      recording = action
      warning = error.localizedDescription
    }
  }

  private func record(_ event: NSEvent) -> Bool {
    guard let recording else { return false }
    if event.isARepeat { return true }
    switch event.keyCode {
    case 53: finish()
    case 51, 117:
      if event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
        assign(nil, to: recording)
      } else {
        warning = L("这个组合已保留，请换一个。", "This shortcut is reserved. Try another.")
      }
    case 48:
      finish()
      return false
    default:
      if let key = KeyboardShortcut(event: event) {
        assign(key, to: recording)
      } else {
        warning = L("请试试字母、数字、方向键或空格。", "Try a letter, number, arrow or Space.")
      }
    }
    return true
  }
}
