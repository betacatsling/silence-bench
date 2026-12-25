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
  var issues = [String]()
  var report = [String]()

  // A change of direction is valid once during a deliberate fast reversal.
  // Bound the largest step by travel, not screen size. Leave a small floor
  // for rounding and chroma noise. A delayed capture can also trip this check.
  mutating func track(
    _ label: String, _ key: KeyPath<Sample, Int>, target: Int,
    jitter: Int = 5, reverse: Bool = false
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
    if reverse { direction = label == "inspector" ? 1 : -1 }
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

  // Study answers and system settings replace content instantly. Check for
  // blank frames and a return to the old content, not for a sliding transition.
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
    if frames.contains(where: { !$0.ink.contains(where: { $0 > 0 }) }) { issues.append("blank") }
    if w < 800 {
      if ["previewWords", "previewRead"].contains(action) {
        track("glass", \.tab, target: w / 2 + (action == "previewWords" ? 6 : -48), jitter: 9)
      } else if let index = ["general", "audio", "dictionary", "shortcuts"].firstIndex(of: action) {
        replacement()
        if abs(b.settingsTab - (w / 2 + (index * 56 - 84))) > 8 {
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
    let readX = w - 1 - min(465, max(310, Int(Double(w - inset) * 0.4)))
    let tabX = inset + 46
    switch action {
    case "hide", "show", "reverse":
      let reading = abs(a.divider - readX) < 6 || (action == "show" && a.divider > w / 2)
      let hide = action == "hide"
      let reverse = action == "reverse"
      let readHidden = w - 1 - min(465, max(310, Int(Double(w) * 0.4)))
      let x = reading ? (hide ? readHidden : readX) : (hide ? max(308, list) : initial.divider)
      if inset < 203 { issues.append("sidebar too narrow") }
      track("side", \.side, target: hide ? 0 : initial.side, reverse: reverse)
      track(
        "divider", \.divider, target: x,
        reverse: reverse && abs(x - max(308, list)) > 40 && !reading)
      track(
        "glass", \.tab, target: (hide ? 162 : tabX) + (reading ? 0 : 54), jitter: 16,
        reverse: reverse)
      if frames.contains(where: { abs($0.star - (w - 28)) > 6 }) { issues.append("star drift") }
      if !reading && frames.contains(where: { !$0.searchVisible }) {
        issues.append("search clipped")
      }
    case "read", "words":
      track("divider", \.divider, target: action == "read" ? readX : initial.divider)
      track("glass", \.tab, target: tabX + (action == "read" ? 0 : 54), jitter: 13)
    case "closeInspector", "openInspector", "reverseInspector":
      track(
        "inspector", \.divider, target: action == "closeInspector" ? w : readX,
        reverse: action == "reverseInspector")
      if frames.contains(where: { abs($0.tab - tabX) > 16 }) { issues.append("reading tab moved") }
    case "search", "filter", "escape":
      if frames.contains(where: {
        abs($0.lowerDivider - initial.divider) > 3 || abs($0.star - (w - 28)) > 6
      }) {
        issues.append("search layout shifted")
      }
      if (b.tab >= 0) != (action == "escape") { issues.append("search visibility") }
      if action != "search" { replacement() }
    case "study", "reveal", "known", "forgot", "undo", "library":
      replacement()
      if action == "library" {
        if abs(b.divider - initial.divider) > 4 || b.tab < 0 { issues.append("did not return") }
      } else {
        let front = ["study", "known", "forgot"].contains(action)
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
