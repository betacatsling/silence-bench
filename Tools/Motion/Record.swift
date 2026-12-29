import AppKit
import ScreenCaptureKit

// Only drive the disposable process launched by check-motion.zsh.
struct QA {
  let app: NSRunningApplication
  var recordingWindow: AXUIElement?
  var root: AXUIElement { AXUIElementCreateApplication(app.processIdentifier) }

  func get(_ item: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(item, name as CFString, &value)
    return value
  }

  func window() throws -> AXUIElement {
    if let recordingWindow { return recordingWindow }
    guard let win = (get(root, "AXWindows") as? [AXUIElement])?.first else {
      throw Failure("Missing QA window")
    }
    return win
  }

  // A hidden title bar can still expose enabled AX buttons. Check what
  // actually receives a click at each button's center, without pressing it.
  func checkWindowControls() throws {
    let win = try window()
    for key in ["AXCloseButton", "AXMinimizeButton", "AXZoomButton"] {
      guard let element = get(win, key) else { throw Failure("Missing " + key) }
      let button = element as! AXUIElement
      var origin = CGPoint.zero
      var size = CGSize.zero
      guard get(button, "AXEnabled") as? Bool == true,
        let position = get(button, "AXPosition"), let bounds = get(button, "AXSize"),
        AXValueGetValue(position as! AXValue, .cgPoint, &origin),
        AXValueGetValue(bounds as! AXValue, .cgSize, &size),
        size.width > 0, size.height > 0
      else { throw Failure("Unavailable " + key) }
      var hit: AXUIElement?
      let x = Float(origin.x + size.width / 2)
      let y = Float(origin.y + size.height / 2)
      guard AXUIElementCopyElementAtPosition(root, x, y, &hit) == .success,
        let hit, CFEqual(hit, button)
      else { throw Failure("Window control obscured: " + key) }
    }
  }

  func button(_ item: AXUIElement, _ name: String) -> AXUIElement? {
    if get(item, "AXRole") as? String == "AXButton",
      get(item, "AXTitle") as? String == name || get(item, "AXDescription") as? String == name
        || get(item, "AXIdentifier") as? String == name
    {
      return item
    }
    for child in get(item, "AXChildren") as? [AXUIElement] ?? [] {
      if let found = button(child, name) { return found }
    }
    return nil
  }

  func press(_ name: String) throws {
    guard let b = button(try window(), name),
      AXUIElementPerformAction(b, "AXPress" as CFString) == .success
    else { throw Failure("Unavailable QA button: " + name) }
  }

  func row(_ text: String) throws -> AXUIElement {
    func visit(_ item: AXUIElement, row: AXUIElement?) -> AXUIElement? {
      let role = get(item, "AXRole") as? String
      let parent = role == "AXRow" ? item : row
      if role == "AXStaticText",
        ["AXTitle", "AXDescription", "AXValue"].contains(where: { get(item, $0) as? String == text }
        ), let parent
      {
        return parent
      }
      for child in get(item, "AXChildren") as? [AXUIElement] ?? [] {
        if let result = visit(child, row: parent) { return result }
      }
      return nil
    }
    guard let row = visit(try window(), row: nil) else {
      throw Failure("Cannot find QA row: " + text)
    }
    return row
  }

  func selectRow(_ text: String) throws {
    guard
      AXUIElementSetAttributeValue(try row(text), "AXSelected" as CFString, kCFBooleanTrue)
        == .success
    else {
      throw Failure("Cannot select QA row: " + text)
    }
  }

  func key(_ code: CGKeyCode, text: String? = nil, flags: CGEventFlags = []) {
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
      if let text {
        let bytes = Array(text.utf16)
        event.keyboardSetUnicodeString(stringLength: bytes.count, unicodeString: bytes)
      }
      event.flags = flags
      event.postToPid(app.processIdentifier)
    }
  }
}

struct Failure: Error, CustomStringConvertible {
  let description: String
  init(_ message: String) { description = message }
}

final class Recorder: NSObject, SCRecordingOutputDelegate {
  private let lock = NSLock()
  private var startedAt: Double?
  private var complete = false
  private var failure: Error?
  var start: Double? { lock.withLock { startedAt } }
  var finished: Bool { lock.withLock { complete } }
  var error: Error? { lock.withLock { failure } }
  func recordingOutputDidStartRecording(_ output: SCRecordingOutput) {
    lock.withLock { startedAt = CACurrentMediaTime() }
  }
  func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) {
    lock.withLock { complete = true }
  }
  func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) {
    lock.withLock { failure = error }
  }
}

@main struct Capture {
  static func pause(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }

  static func main() async {
    do { try await run() } catch {
      print("Motion test error: \(error)")
      exit(2)
    }
  }

  static func run() async throws {
    let args = CommandLine.arguments
    if args.dropFirst().first == "--screens" {
      for (i, display) in NSScreen.screens.enumerated() {
        print(
          i, Int(display.visibleFrame.width), Int(display.visibleFrame.height),
          display.maximumFramesPerSecond)
      }
      return
    }
    guard args.count == 6, let pid = Int32(args[1]),
      let width = Int(args[2]), let height = Int(args[3]),
      let index = Int(args[4]), NSScreen.screens.indices.contains(index)
    else { throw Failure("Expected QA PID, width, height, screen index, output directory") }
    // Cold starts can take longer than a fixed sleep. Do not send input until
    // Launch Services and accessibility both identify the disposable app.
    var target: QA?
    var activated = false
    for _ in 0..<100 {
      if let app = NSRunningApplication(processIdentifier: pid),
        app.bundleIdentifier?.hasPrefix("local.SilenceBench.Motion.") == true,
        app.bundleIdentifier?.hasSuffix(".FolioQA") == true,
        app.isFinishedLaunching
      {
        // A new window can be off the current Space. Bring up only the
        // verified disposable process before asking AX for its windows.
        if !activated {
          activated = app.activate(options: [.activateAllWindows])
        }
        let qa = QA(app: app)
        if let main = try? qa.window() {
          target = QA(app: app, recordingWindow: main)
          break
        }
      }
      try await pause(100)
    }
    guard let qa = target else { throw Failure("QA window did not become ready") }
    let screen = NSScreen.screens[index]
    try await pause(350)
    let out = URL(fileURLWithPath: args[5], isDirectory: true)
    // Resizing or toggling the sidebar can correct a stale launch appearance.
    // Check the untouched window first, including the embedded vocabulary list.
    try await checkLaunch(qa, out, size: CGSize(width: width, height: height), screen: screen)
    #if MOTION_TIMING
      let window = try await recordingWindow(qa, settings: false)
      try await MotionTiming().run(qa, window: window, out: out, hz: screen.maximumFramesPerSecond)
    #else
      // Refresh the accessibility tree before locating nested hosting views.
      try qa.checkWindowControls()
      try qa.press("隐藏边栏")
      try await pause(350)
      try qa.checkWindowControls()
      try qa.press("显示边栏")
      try await pause(500)
      try qa.checkWindowControls()
      print("Window controls hit-tested before, during and after sidebar collapse")
      try await capture(qa, out, expectedSize: CGSize(width: width, height: height))
      if !qa.app.isActive { qa.app.activate(options: [.activateAllWindows]) }
      try qa.press("设置")
      // AXWindows can be empty during a Space change, or still list the main
      // window first. Wait for the same settings window that we will record.
      for _ in 0..<60 {
        try await pause(100)
        for window in qa.get(qa.root, "AXWindows") as? [AXUIElement] ?? [] {
          var size = CGSize.zero
          guard let value = qa.get(window, "AXSize"),
            AXValueGetValue(value as! AXValue, .cgSize, &size), size.width == 500
          else { continue }
          try await pause(500)
          try await capture(QA(app: qa.app, recordingWindow: window), out, expectedSize: nil)
          return
        }
      }
      throw Failure("Settings window did not become ready")
    #endif
  }

  static func recordingWindow(_ qa: QA, settings: Bool) async throws -> SCWindow {
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard
      let window = content.windows.first(where: {
        $0.owningApplication?.processID == qa.app.processIdentifier
          && (settings ? $0.frame.width == 500 : $0.frame.width >= 900)
      })
    else { throw Failure("QA window missing from screen capture") }
    return window
  }

  static func checkLaunch(_ qa: QA, _ dir: URL, size: CGSize, screen: NSScreen) async throws {
    let window = try await recordingWindow(qa, settings: false)
    let center = CGPoint(
      x: window.frame.midX, y: NSScreen.screens[0].frame.maxY - window.frame.midY)
    guard screen.frame.contains(center), window.frame.size == size else {
      throw Failure("Expected launch at \(size) on \(screen.localizedName), got \(window.frame)")
    }
    let config = SCStreamConfiguration()
    config.width = Int(window.frame.width)
    config.height = Int(window.frame.height)
    config.ignoreShadowsSingleWindow = true
    config.showsCursor = false
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config)
    let expected = try String(contentsOf: dir.appendingPathComponent("appearance"), encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    // The QA library opens with a 222 pt sidebar and a 400 pt vocabulary list.
    // Average a patch in each pane so individual glyphs cannot flip the result.
    let bitmap = NSBitmapImageRep(cgImage: image)
    for (pane, x) in [("list", 340), ("detail", image.width - 170)] {
      var dark = 0
      for y in stride(from: 120, to: 420, by: 10) {
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
          throw Failure("Missing launch image sample")
        }
        if color.greenComponent < 0.5 { dark += 1 }
      }
      guard (dark > 15) == (expected == "dark") else {
        throw Failure("Wrong launch appearance in \(pane), expected \(expected)")
      }
    }
    print("Launch", expected, "list and detail OK")
  }

  static func capture(_ qa: QA, _ dir: URL, expectedSize: CGSize?) async throws {
    let settings = expectedSize == nil
    let window = try await recordingWindow(qa, settings: settings)
    if let expectedSize,
      abs(window.frame.width - expectedSize.width) > 1
        || abs(window.frame.height - expectedSize.height) > 1
    {
      throw Failure("Requested \(expectedSize), got \(window.frame.size)")
    }
    let config = SCStreamConfiguration()
    config.width = Int(window.frame.width)
    config.height = Int(window.frame.height)
    // Absorb brief encoder stalls without dropping a display update
    // when the capture clock and display clock drift apart.
    config.queueDepth = 6
    config.minimumFrameInterval = .zero
    config.ignoreShadowsSingleWindow = true
    config.showsCursor = false
    config.capturesAudio = false
    let name = settings ? "settings" : "main"
    let stream = SCStream(
      filter: SCContentFilter(desktopIndependentWindow: window), configuration: config,
      delegate: nil)
    let options = SCRecordingOutputConfiguration()
    options.outputURL = dir.appendingPathComponent(name + ".mp4")
    options.outputFileType = .mp4
    let delegate = Recorder()
    let recording = SCRecordingOutput(configuration: options, delegate: delegate)
    try stream.addRecordingOutput(recording)
    try await stream.startCapture()
    for _ in 0..<100 where delegate.start == nil && delegate.error == nil { try await pause(30) }
    guard let start = delegate.start else {
      throw delegate.error ?? Failure("Recording failed to start")
    }
    var events = [String]()
    // Reserve a full transition plus settled frames on either side.
    var delay = 350
    func action(_ label: String, _ button: String, reverse: String? = nil) async throws {
      try await pause(delay)
      switch label {
      case "read":
        // The first reader open also constructs the TextKit document.
        delay = 650
      case "hideSearch", "showSearch", "reverseSearch", "hide", "show", "reverse", "words",
        "closeInspector", "openInspector", "closeDetail", "openDetail", "readClosed", "wordsClosed",
        "reverseInspector", "previewWords", "previewRead":
        delay = 420
      case "reveal", "conceal": delay = 560
      // A new screen also needs to attach its scroll views. Do not count
      // that work as part of the following gesture on a busy display.
      case "study", "library": delay = 820
      case "search": delay = 650
      case "escape", "themes", "selectWord", "coast", "fold", "unfold": delay = 460
      default: delay = 270
      }
      events.append("\(Int((CACurrentMediaTime()-start)*1000)) \(label)")
      switch label {
      case "all", "stars", "otherBook", "coast", "chapter", "selectWord": try qa.selectRow(button)
      case "reverseSearch":
        // Inactive windows don't reliably dispatch menu shortcuts. Hold the
        // same toggle so the second press needn't search the tree mid-slide.
        if qa.app.isActive {
          qa.key(1, flags: [.maskControl, .maskCommand])
          try await pause(145)
          qa.key(1, flags: [.maskControl, .maskCommand])
        } else {
          guard let toggle = qa.button(try qa.window(), "隐藏边栏") else {
            throw Failure("Missing sidebar toggle")
          }
          for press in 0..<2 {
            if press == 1 { try await pause(145) }
            guard AXUIElementPerformAction(toggle, "AXPress" as CFString) == .success else {
              throw Failure("Cannot press sidebar toggle")
            }
          }
        }
      case "filter": qa.key(0, text: "shore")
      case "escape": qa.key(53)
      case "conceal":
        if !qa.app.isActive {
          qa.app.activate(options: [.activateAllWindows])
          try await pause(120)
        }
        qa.key(53)
      default: try qa.press(button)
      }
      if let reverse {
        try await pause(105)
        try qa.press(reverse)
      }
    }
    if settings {
      try await action("previewWords", "词汇")
      try await action("previewRead", "阅读")
      try await action("themes", "主题")
      let profile = try String(contentsOf: dir.appendingPathComponent("theme"), encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let original = ["fit", "fill"].contains(profile) ? "crayon" : profile
      let alternate = original == "ember" ? "classic" : "ember"
      try await action("theme-" + alternate, "theme." + alternate)
      try await action("theme-" + original, "theme." + original)
      try await action("audio", "发音")
      try await action("dictionary", "词典")
      try await action("shortcuts", "快捷键")
      try await action("general", "通用")
    } else {
      try await action("selectWord", "shore")
      try await action("selectWord", "ripple")
      try await action("selectWord", "tide")
      try await action("hide", "隐藏边栏")
      try await action("show", "显示边栏")
      try await action("reverse", "隐藏边栏", reverse: "显示边栏")
      try await action("read", "阅读")
      try await action("hide", "隐藏边栏")
      try await action("show", "显示边栏")
      try await action("closeInspector", "显示或隐藏释义")
      try await action("openInspector", "显示或隐藏释义")
      try await action("reverseInspector", "显示或隐藏释义", reverse: "显示或隐藏释义")
      try await action("words", "词汇")
      // Closing either side must also survive a tab change and reopen at
      // the original divider, in both directions.
      try await action("closeDetail", "显示或隐藏详情")
      try await action("readClosed", "阅读")
      try await action("openInspector", "显示或隐藏释义")
      try await action("closeInspector", "显示或隐藏释义")
      try await action("wordsClosed", "词汇")
      try await action("openDetail", "显示或隐藏详情")
      // Returning to a filtered word list keeps the inspector mounted.
      // Check both edges before search changes the toolbar or the selection.
      try await action("hide", "隐藏边栏")
      try await action("show", "显示边栏")
      try await action("search", "搜索")
      try await action("hideSearch", "隐藏边栏")
      try await action("showSearch", "显示边栏")
      try await action("reverseSearch", "")
      try await action("filter", "")
      try await action("escape", "")
      try await action("study", "开始学习")
      try await action("reveal", "看释义")
      try await action("conceal", "")
      try await action("reveal", "看释义")
      try await action("known", "记得")
      try await action("undo", "撤销上一次作答")
      try await action("forgot", "忘了")
      try await action("undo", "撤销上一次作答")
      try await action("library", "资料库")
      try await action("all", "全部单词")
      try await action("stars", "单词本")
      try await action("otherBook", "远洋摘录")
      try await action("coast", "海岸手记")
      try await action("fold", "海岸手记 · 收起分组")
      try await action("unfold", "海岸手记 · 展开分组")
      try await action("chapter", "01 · 潮间带")
    }
    try await pause(650)
    try await stream.stopCapture()
    for _ in 0..<150 where !delegate.finished && delegate.error == nil { try await pause(30) }
    guard delegate.finished else { throw delegate.error ?? Failure("Recording incomplete") }
    try events.joined(separator: "\n").write(
      to: dir.appendingPathComponent(name + ".events"), atomically: true, encoding: .utf8)
    print(name, config.width, config.height, events.count)
  }
}
