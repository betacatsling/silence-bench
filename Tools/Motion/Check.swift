import Foundation

struct InvalidInput: Error, CustomStringConvertible {
  let description: String
  init(_ message: String) { description = message }
}

struct Action {
  let ms: Double
  let name: String
  static func read(_ url: URL) throws -> [Action] {
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    var result = [Action]()
    for line in lines {
      let fields = line.split(separator: " ")
      guard fields.count == 2, let ms = Double(fields[0]), ms.isFinite,
        ms > (result.last?.ms ?? 0)
      else { throw InvalidInput("Invalid event: \(line)") }
      result.append(Action(ms: ms, name: String(fields[1])))
    }
    guard !result.isEmpty else { throw InvalidInput("No events") }
    return result
  }

  // Older sidebar-only recordings have no event log. Derive bursts from
  // motion separated by a rest. Include the previous settled sample.
  static func sidebarReplay(_ frames: [Sample]) throws -> [Action] {
    var starts = [Double]()
    var last = -Double.infinity
    for (a, b) in zip(frames, frames.dropFirst()) {
      guard abs(b.divider - a.divider) > 1 || abs(b.side - a.side) > 2 else { continue }
      if b.ms - last > 180 { starts.append(b.ms - 40) }
      last = b.ms
    }
    let actions = ["hide", "show", "read", "hide", "show", "words", "reverse", "reverse"]
    guard starts.count == actions.count else {
      throw InvalidInput("Expected eight gestures or a matching .events file")
    }
    return zip(starts, actions).map { Action(ms: $0.0, name: $0.1) }
  }
}

struct Check {
  let frames: [Sample]
  let theme: MotionTheme
  var legacy = false
  var issues = [String]()
  var report = [String]()

  // A change of direction is valid once during a deliberate fast reversal.
  // Bound the largest step by travel, not screen size. Leave a small floor
  // for rounding and chroma noise. A delayed capture can also trip this check.
  mutating func track(
    _ label: String, _ key: KeyPath<Sample, Int>, target: Int,
    jitter: Int = 5, reverse: Bool = false, openingRight: Bool = false
  ) {
    let values = frames.map { $0[keyPath: key] }
    guard let start = values.first, let end = values.last, !values.contains(-1) else {
      issues.append(label + " lost")
      return
    }
    let travel = values.max()! - values.min()!
    let largest = zip(values, values.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    report.append("\(label)=\(largest)")
    if abs(end - target) > jitter { issues.append(label + " endpoint \(end) expected \(target)") }
    if reverse && travel < 35 { issues.append(label + " no reversal") }
    if largest > max(jitter * 2, Int(Double(travel) * 0.24) + 4) { issues.append(label + " jump") }
    var direction = end >= start ? 1 : -1
    if reverse { direction = openingRight ? 1 : -1 }
    var extreme = start
    var turned = false
    for x in values {
      if (x - extreme) * direction >= 0 {
        extreme = x
      } else if abs(x - extreme) > jitter {
        if reverse && !turned {
          direction *= -1
          turned = true
          extreme = x
        } else {
          issues.append(label + " backtrack")
          break
        }
      }
    }
  }

  // The title or headword should travel with the center of its own column,
  // even if its two edges move by different distances. Lower lines should
  // stay on the same baseline instead of jumping when a sentence rewraps.
  mutating func checkText(article: Bool, shift: Int, reverse: Bool = false) {
    let x: KeyPath<Sample, Int> = article ? \.headingX : \.wordX
    let y: KeyPath<Sample, Int> = article ? \.sentenceY : \.noteY
    let label = article ? "title" : "headword"
    let start = frames[0][keyPath: x]
    track(label, x, target: start + shift, reverse: reverse, openingRight: article)
    if !article {
      // A word page keeps a fixed measure centered between the moving
      // divider and the window edge, even on the first frame of a click.
      let origin = 2 * start - frames[0].divider
      let drift = frames.map { abs(2 * $0.wordX - $0.divider - origin) }.max()! / 2
      report.append("marginΔ=\(drift)")
      if drift > 4 { issues.append("word column shifted") }
    }
    let rows = frames.map { $0[keyPath: y] }
    let drift = rows.max()! - rows.min()!
    report.append("lineΔ=\(drift)")
    if rows.contains(-1) || drift > 4 { issues.append("text reflow") }
  }

  // Study answers, word changes and settings all replace content. A
  // transition may pass through intermediate states without flashing back.
  mutating func replacement() {
    let a = frames.first!
    let b = frames.last!
    let change = a.distance(to: b)
    report.append("inkΔ=\(change)")
    if change < 100 {
      issues.append("no content change")
      return
    }
    var reached = false
    for f in frames {
      if f.distance(to: b) < change / 5 { reached = true }
      if reached && f.distance(to: a) < change / 5 {
        issues.append("old page flashed")
        break
      }
    }
  }

  mutating func run(_ action: String, initial: Sample) {
    guard frames.count >= 2, let a = frames.first, let b = frames.last else {
      issues.append("missing samples")
      return
    }
    let w = a.width
    if ["hide", "show", "reverse", "closeInspector", "openInspector", "reverseInspector"].contains(
      action)
    {
      let deltas = frames.compactMap { $0.paperDifference(from: a) }
      let peak = deltas.max() ?? 0
      report.append("paperΔ=\(peak)")
      if deltas.count != frames.count || peak > 8 { issues.append("background changed") }
    }
    if frames.contains(where: { !$0.ink.contains(where: { $0 > 0 }) }) { issues.append("blank") }
    if w < 800 {
      if ["previewWords", "previewRead"].contains(action) {
        track("glass", \.tab, target: w / 2 + (action == "previewWords" ? 6 : -48), jitter: 9)
      } else if action == "themes" {
        replacement()
        if b.selectedTheme != theme.palette(legacy: legacy) { issues.append("wrong launch theme") }
        if theme == .fill || theme == .fit, b.imageLayout != theme {
          issues.append("wrong image layout")
        }
        if abs(b.settingsTab - initial.settingsTab - 56) > 8 { issues.append("wrong settings tab") }
      } else if action.hasPrefix("theme-"),
        let target = MotionTheme(rawValue: String(action.dropFirst(6)))
      {
        let selected = frames.compactMap(\.selectedTheme)
        let changes = zip(selected, selected.dropFirst()).filter { $0 != $1 }.count
        if b.selectedTheme != target || changes != 1 {
          issues.append("theme selection flashed or missed")
        }
        if frames.contains(where: { abs($0.settingsTab - a.settingsTab) > 8 }) {
          issues.append("settings tab moved")
        }
      } else if let index = ["general", "audio", "dictionary", "shortcuts"].firstIndex(of: action) {
        replacement()
        // General is the first tab. The other three are aligned to the
        // right end of the centered toolbar, even with extra tabs in between.
        let expected = index == 0 ? initial.settingsTab : w - initial.settingsTab - (3 - index) * 56
        if initial.settingsTab < 0 || abs(b.settingsTab - expected) > 8 {
          issues.append("wrong settings tab")
        }
      } else {
        issues.append("unknown settings action")
      }
      return
    }
    // The opening frame supplies the user's sidebar and list widths.
    let inset = initial.side + 14
    let list = initial.divider - inset
    let readX = initial.divider
    let tabX = inset + 46
    switch action {
    case "hide", "show", "reverse":
      // Count only visible divider changes, excluding repeated capture frames
      // and the rest before and after a gesture. Reversals include a pause.
      if action != "reverse" {
        let times = zip(frames, frames.dropFirst()).compactMap { a, b in
          a.divider != b.divider ? b.ms : nil
        }
        if let start = times.first, let end = times.last, end > start {
          let rate = Double(times.count - 1) * 1000 / (end - start)
          report.append("positions=\(times.count) dividerFPS=\(String(format: "%.1f", rate))")
        }
      }
      let reading = a.tab < (action == "show" ? 162 : tabX) + 27
      let hide = action == "hide"
      let reverse = action == "reverse"
      let x = hide ? max(390, list) : initial.divider
      if inset < 203 { issues.append("sidebar too narrow") }
      track("side", \.side, target: hide ? 0 : initial.side, reverse: reverse)
      track(
        "divider", \.divider, target: x,
        reverse: reverse && abs(x - max(390, list)) > 40 && !reading)
      track(
        "glass", \.tab, target: (hide ? 162 : tabX) + (reading ? 0 : 54), jitter: 16,
        reverse: reverse)
      let leftChange = reading ? (hide ? -inset : inset) : 0
      checkText(article: reading, shift: (x - a.divider + leftChange) / 2, reverse: reverse)
      if frames.contains(where: { abs($0.star - (w - 28)) > 6 }) { issues.append("star drift") }
      if !reading && frames.contains(where: { !$0.searchVisible }) {
        issues.append("search clipped")
      }
    case "read", "words":
      // The linked example starts on the same word in both modes. A smooth
      // divider can still hide an abrupt font change on the first frame.
      let widths = frames.map(\.wordWidth)
      let drift = widths.max()! - widths.min()!
      report.append("wordWidthΔ=\(drift)")
      if widths.contains(-1) || drift > 3 { issues.append("headword resized or missing") }
      let centered = max(0, w - readX - 1 - 732) / 2
      track("headword", \.wordX, target: action == "read" ? readX + centered + 26 : initial.wordX)
      let driftX = frames.map { abs($0.divider - initial.divider) }.max() ?? w
      report.append("dividerΔ=\(driftX)")
      if driftX > 2 { issues.append("mode changed divider position") }
      track("glass", \.tab, target: tabX + (action == "read" ? 0 : 54), jitter: 13)
    case "readClosed", "wordsClosed":
      if frames.contains(where: { $0.divider != w }) { issues.append("right pane reopened") }
      track("glass", \.tab, target: tabX + (action == "readClosed" ? 0 : 54), jitter: 13)
    case "closeDetail", "openDetail":
      track("detail", \.divider, target: action == "closeDetail" ? w : initial.divider)
      if frames.contains(where: { abs($0.tab - tabX - 54) > 16 }) {
        issues.append("word tab moved")
      }
    case "closeInspector", "openInspector", "reverseInspector":
      track(
        "inspector", \.divider, target: action == "closeInspector" ? w : readX,
        reverse: action == "reverseInspector", openingRight: true)
      checkText(
        article: true, shift: ((action == "closeInspector" ? w : readX) - a.divider) / 2,
        reverse: action == "reverseInspector")
      if frames.contains(where: { abs($0.tab - tabX) > 16 }) { issues.append("reading tab moved") }
    case "all", "stars", "otherBook", "coast", "fold", "unfold", "chapter", "selectWord":
      if action == "fold" || action == "unfold" {
        let expected = action == "unfold"
        let direction = expected ? 1 : -1
        var furthest = direction * a.nextBookY
        var backtrack = 0
        for frame in frames {
          let y = direction * frame.nextBookY
          furthest = max(furthest, y)
          backtrack = max(backtrack, furthest - y)
        }
        let travel = direction * (b.nextBookY - a.nextBookY)
        report.append("bookTravel=\(travel) backtrack=\(backtrack)")
        if b.chaptersVisible != expected || a.chaptersVisible == expected
          || travel < 48 || backtrack > 6 || frames.contains(where: { $0.nextBookY < 0 })
        {
          issues.append("chapter disclosure")
        }
      } else {
        replacement()
      }
      if frames.contains(where: { abs($0.divider - initial.divider) > 4 }) {
        issues.append("list divider moved")
      }
      if ["fold", "unfold", "chapter"].contains(action) {
        let rowShift = frames.map { abs($0.firstRowY - initial.firstRowY) }.max() ?? 0
        report.append("rowΔ=\(rowShift)")
        if initial.firstRowY < 0 || rowShift > 4 {
          issues.append("word rows moved")
        }
        if frames.contains(where: { abs($0.wordX - initial.wordX) > 4 }) {
          issues.append("word moved")
        }
      }
    case "hideSearch", "showSearch", "reverseSearch":
      let reverse = action == "reverseSearch"
      let hide = action == "hideSearch"
      track(
        "divider", \.lowerDivider, target: hide ? max(390, list) : initial.divider, reverse: reverse
      )
      track("magnifier", \.searchX, target: hide ? 146 : inset + 30, reverse: reverse)
      // macOS may still be dismissing its search suggestions in the lead-in.
      // Ignore only covered frames before the gesture, never a missing badge
      // once either the field or divider has started moving.
      var moving = false
      let visible = frames.filter { frame in
        if frame.lowerDivider != a.lowerDivider || abs(frame.searchX - a.searchX) > 1 {
          moving = true
        }
        return moving || frame.divider != w || frame.markerX != -1
      }
      let drift = visible.map { abs($0.lowerDivider - $0.markerX - 19) }.max() ?? w
      report.append("markerΔ=\(drift)")
      if drift > 6 { issues.append("row detached from divider") }
      if frames.contains(where: { !$0.searchVisible }) { issues.append("clear button clipped") }
    case "search", "filter", "escape":
      if frames.contains(where: {
        abs($0.lowerDivider - initial.divider) > 3 || abs($0.star - (w - 28)) > 6
      }) {
        issues.append("search layout shifted")
      }
      if (b.tab >= 0) != (action == "escape") { issues.append("search visibility") }
      if action != "search" { replacement() }
    case "study", "reveal", "conceal", "known", "forgot", "undo", "library":
      replacement()
      if action == "library" {
        if abs(b.divider - initial.divider) > 4 || b.tab < 0 { issues.append("did not return") }
      } else {
        let front = ["study", "conceal", "known", "forgot"].contains(action)
        if !(front ? b.studyButton > 135 : (40...130).contains(b.studyButton)) {
          issues.append("wrong study buttons")
        }
        if action != "study" {
          if frames.contains(where: { $0.studyButton < 40 }) { issues.append("missing action") }
          if frames.contains(where: {
            $0.libraryButton < 0 || abs($0.libraryButton - a.libraryButton) > 5
          }) {
            issues.append("library button moved")
          }
        }
      }
    default: issues.append("unknown action")
    }
  }
}
