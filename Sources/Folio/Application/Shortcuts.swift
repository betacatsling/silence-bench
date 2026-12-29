import SwiftUI

enum ShortcutAction: String, CaseIterable {
  case reveal, missed, known
  case readWord, readExample
  case addToNotebook = "bookmark"  // Preserve customized shortcuts.
  case copyWord
  case start, library, search, newWord, importBook, catalog, exportList

  static let review: [Self] = [.reveal, .missed, .known]
  static let word: [Self] = [.readWord, .readExample, .addToNotebook, .copyWord]
  static let navigation: [Self] = [
    .start, .library, .search, .newWord, .importBook, .catalog, .exportList,
  ]

  var title: String {
    switch self {
    case .reveal: L("看释义", "Reveal")
    case .missed: L("忘了", "Missed")
    case .known: L("记得", "Got it")
    case .readWord: L("朗读单词", "Read Word")
    case .readExample: L("朗读例句", "Read Example")
    case .addToNotebook: L("加入单词本", "Add to Notebook")
    case .copyWord: L("复制单词", "Copy Word")
    case .start: L("开始学习", "Start Studying")
    case .library: L("返回资料库", "Back to Library")
    case .search: L("搜索", "Search")
    case .newWord: L("新建单词", "New Word")
    case .importBook: L("导入词书…", "Import Book…")
    case .catalog: L("浏览内置词书…", "Browse Built-in Books…")
    case .exportList: L("导出当前列表为 CSV…", "Export List as CSV…")
    }
  }

  var defaultKey: KeyboardShortcut {
    switch self {
    case .reveal: .init(.space, modifiers: [])
    case .missed: .init(.leftArrow, modifiers: [])
    case .known: .init(.rightArrow, modifiers: [])
    case .readWord: .init("r")
    case .readExample: .init("r", modifiers: [.shift, .command])
    case .addToNotebook: .init("d")
    case .copyWord: .init("c", modifiers: [.shift, .command])
    case .start: .init(.return)
    case .library: .init("l")
    case .search: .init("f")
    case .newWord: .init("n")
    case .importBook: .init("i")
    case .catalog: .init("b", modifiers: [.shift, .command])
    case .exportList: .init("e", modifiers: [.shift, .command])
    }
  }
}

extension KeyboardShortcut {
  init?(event: NSEvent) {
    // Arrows also carry the function and numeric-pad flags. Neither is a user modifier.
    let flags = event.modifierFlags
    var modifiers: EventModifiers = []
    if flags.contains(.command) { modifiers.insert(.command) }
    if flags.contains(.option) { modifiers.insert(.option) }
    if flags.contains(.control) { modifiers.insert(.control) }
    if flags.contains(.shift) { modifiers.insert(.shift) }
    let key: KeyEquivalent
    switch event.specialKey {
    case .leftArrow: key = .leftArrow
    case .rightArrow: key = .rightArrow
    case .downArrow: key = .downArrow
    case .upArrow: key = .upArrow
    case .enter, .carriageReturn: key = .return
    default:
      let text =
        (event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "")
        .lowercased()
      guard text.count == 1, let c = text.first, let ascii = c.asciiValue,
        (32...126).contains(ascii)
      else { return nil }
      key = KeyEquivalent(c)
    }
    self.init(key, modifiers: modifiers)
  }

  var displayName: String {
    var result = ""
    if modifiers.contains(.control) { result += "⌃" }
    if modifiers.contains(.option) { result += "⌥" }
    if modifiers.contains(.shift) { result += "⇧" }
    if modifiers.contains(.command) { result += "⌘" }
    switch key {
    case .leftArrow: return result + "←"
    case .rightArrow: return result + "→"
    case .downArrow: return result + "↓"
    case .upArrow: return result + "↑"
    case .return: return result + "↩"
    case .space: return result + L("空格", "Space")
    default: return result + String(key.character).uppercased()
    }
  }
}

struct Shortcuts {
  // Only overrides are persisted. An empty key explicitly disables a default.
  private struct Override: Codable {
    let key: String
    let modifiers: Int

    init(_ shortcut: KeyboardShortcut?) {
      key = shortcut.map { String($0.key.character) } ?? ""
      modifiers = shortcut?.modifiers.rawValue ?? 0
    }

    var shortcut: KeyboardShortcut? {
      key.first.map { KeyboardShortcut(KeyEquivalent($0), modifiers: .init(rawValue: modifiers)) }
    }
  }

  private static let defaultsKey = "keyboardShortcuts"
  private var overrides = [String: Override]()
  var customized: Bool { !overrides.isEmpty }

  static func load(from defaults: UserDefaults = .standard) -> Self {
    guard let data = defaults.data(forKey: defaultsKey),
      let saved = try? JSONDecoder().decode([String: Override].self, from: data)
    else { return Self() }
    return Self(overrides: saved)
  }

  func save(to defaults: UserDefaults = .standard) {
    if overrides.isEmpty {
      defaults.removeObject(forKey: Self.defaultsKey)
    } else {
      defaults.set(try? JSONEncoder().encode(overrides), forKey: Self.defaultsKey)
    }
  }

  subscript(action: ShortcutAction) -> KeyboardShortcut? {
    guard let saved = overrides[action.rawValue] else { return action.defaultKey }
    return saved.shortcut
  }

  func menuKey(_ action: ShortcutAction) -> KeyboardShortcut? {
    guard let key = self[action], key.modifiers.contains(.command) else { return nil }
    return key
  }

  // Leave Command combinations for word actions to the native menu. Single keys
  // are local to study so they never interfere with typing or list navigation.
  func studyAction(for key: KeyboardShortcut, revealed: Bool) -> ShortcutAction? {
    if revealed {
      if self[.missed] == key { return .missed }
      if self[.known] == key { return .known }
    } else if self[.reveal] == key {
      return .reveal
    }
    guard !key.modifiers.contains(.command) else { return nil }
    return ShortcutAction.word.first { self[$0] == key }
  }

  mutating func assign(_ key: KeyboardShortcut?, to action: ShortcutAction) throws {
    if let key {
      if ShortcutAction.navigation.contains(action), !key.modifiers.contains(.command) {
        throw Problem(L("请搭配 ⌘ 使用，以免影响打字。", "Include ⌘ to avoid interfering with typing."))
      }
      if Self.reserved.contains(key) {
        throw Problem(L("这个组合已保留，请换一个。", "This shortcut is reserved. Try another."))
      }
      if let other = ShortcutAction.allCases.first(where: { $0 != action && self[$0] == key }) {
        throw Problem(
          L("已用于「\(other.title)」，请换一个。", "Already used by “\(other.title)”. Try another."))
      }
    }
    overrides[action.rawValue] = key == action.defaultKey ? nil : Override(key)
  }

  private static let reserved: Set<KeyboardShortcut> = [
    .init(","), .init("q"), .init("w"), .init("m"), .init("h"), .init("s"), .init("a"),
    .init("c"), .init("v"), .init("x"), .init("z"), .init("z", modifiers: [.shift, .command]),
    .init(.delete), .init(.space), .init("."), .init("`"),
    .init("q", modifiers: [.shift, .command]),
    .init("f", modifiers: [.control, .command]), .init("s", modifiers: [.control, .command]),
    .init("h", modifiers: [.option, .command]), .init(" ", modifiers: .control),
  ]
}

extension Store {
  func canPerformWordAction(_ action: ShortcutAction) -> Bool {
    guard panel == nil, selectedWord != nil else { return false }
    switch action {
    case .readWord, .copyWord: return true
    case .readExample: return current?[.example].isEmpty == false
    case .addToNotebook:
      guard let current else { return false }
      return library.notebook?[current.word.normal]?.saved(notebookSource(current)) == nil
    default: return false
    }
  }

  func performWordAction(_ action: ShortcutAction) {
    guard canPerformWordAction(action), let word = selectedWord else { return }
    switch action {
    case .readWord: speak(word)
    case .readExample: if let current { speak(current[.example]) }
    case .addToNotebook:
      if let current { addToNotebook(current.word, excerpt: notebookSource(current)) }
    case .copyWord:
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(word, forType: .string)
    default: break
    }
  }
}

/// AppKit sends arrows to scroll views and key equivalents to menus before a normal
/// keyDown. Intercept only while this view is attached to the active, unobstructed window.
struct WindowKeyHandler: NSViewRepresentable {
  var handle: (NSEvent) -> Bool

  func makeNSView(context: Context) -> Host {
    let view = Host()
    view.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view] event in
      guard let view, let window = view.window, window.isKeyWindow, event.window === window,
        window.attachedSheet == nil, NSApp.modalWindow == nil,
        !view.isHiddenOrHasHiddenAncestor,
        (window.firstResponder as? NSTextView)?.isEditable != true
      else { return event }
      return view.handle?(event) == true ? nil : event
    }
    return view
  }

  func updateNSView(_ view: Host, context: Context) { view.handle = handle }

  static func dismantleNSView(_ view: Host, coordinator: ()) {
    if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
    view.handle = nil
  }

  final class Host: NSView {
    var monitor: Any?
    var handle: ((NSEvent) -> Bool)?
  }
}
