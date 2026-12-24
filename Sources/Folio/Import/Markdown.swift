import Foundation

extension SheetData {
  static func markdown(_ text: String) throws -> [[String: String]] {
    let lines = text.components(separatedBy: "\n").map(\.clean)
    var group = ""
    var entries = [[String: String]]()
    var item = [String: String]()
    var supplement: String?
    var afterSource = false
    var table = [String]()
    func flush() {
      if item[.word]?.isEmpty == false { entries.append(item) }
      item = [:]
      supplement = nil
      afterSource = false
    }
    func append(_ k: String, _ v: String) {
      if !v.isEmpty { item[k] = [item[k], v].compactMap { $0 }.joined(separator: "\n") }
    }
    for l in lines where !l.isEmpty {
      if l.hasPrefix("|") && l.hasSuffix("|") {
        let cells = l.dropFirst().dropLast().components(separatedBy: "|").map(\.clean)
        if cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) { continue }
        if table.isEmpty {
          table = cells.map { EntryField.matching($0)?.rawValue ?? $0 }
          continue
        }
        if table.contains(EntryField.word.rawValue) {
          var d = [EntryField.group.rawValue: group]
          for (k, v) in zip(table, cells) where !v.isEmpty { d[k] = v }
          if d[.word] != nil { entries.append(d) }
        }
        continue
      }
      table = []
      if l == "---" {
        flush()
        continue
      }
      if l.hasPrefix("# ") {
        flush()
        group = String(l.dropFirst(2)).clean
        continue
      }
      if l.hasPrefix("## ") {
        flush()
        item = [
          EntryField.word.rawValue: String(l.dropFirst(3)).clean, EntryField.group.rawValue: group,
        ]
        continue
      }
      guard !item.isEmpty else { continue }
      if afterSource && (l.hasPrefix("**再读一处**") || l.hasPrefix("**同形对读**")) {
        let key = l.hasPrefix("**再读一处**") ? "再读一处" : "同形对读"
        let line = l.replacingOccurrences(of: "**" + key + "**", with: "").clean
        append(
          key,
          line.replacingOccurrences(
            of: "\\[([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression))
        supplement = key
      } else if afterSource && l.hasPrefix("另例（自拟）") {
        append("另例（自拟）", String(l.dropFirst("另例（自拟）".count)).clean)
        supplement = nil
      } else if let key = supplement {
        append(key, l.replacingOccurrences(of: "*", with: ""))
        supplement = nil
      } else if l.hasPrefix(">") {
        let field: EntryField = item[.example] == nil ? .example : .translation
        append(field.rawValue, String(l.dropFirst()).clean)
      } else if l.hasPrefix("["), let end = l.firstIndex(of: "]"),
        let split = l.firstIndex(of: "›"), end < split
      {
        item[.source] = String(l.dropFirst().prefix(while: { $0 != "]" }))
        item[.scene] = String(l[l.index(after: split)...]).clean
        let path = String(l[l.index(after: end)..<split]).clean
        if path.hasPrefix("(") && path.hasSuffix(")") {
          item[Entry.sourcePathKey] = String(path.dropFirst().dropLast())
        }
        afterSource = true
      } else if l.contains("**") && (l.hasPrefix("/") || l.hasPrefix("★")) {
        if l.hasPrefix("★") { item[.star] = "1" }
        let parts = l.components(separatedBy: "**")
        item[.meaning] = parts[1]
        let prefix = parts[0].replacingOccurrences(of: "★", with: "").clean
        if let last = prefix.lastIndex(of: "/") {
          item[.ipa] = String(prefix[...last])
          item[.pos] =
            String(prefix[prefix.index(after: last)...]).replacingOccurrences(of: "*", with: "")
            .clean
        }
      } else if let p = l.firstIndex(where: { $0 == "：" || $0 == ":" }),
        let field = EntryField.matching(String(l[..<p]))
      {
        append(field.rawValue, String(l[l.index(after: p)...]).clean)
      } else if !afterSource && item[.meaning] == nil {
        item[.meaning] = l
      } else if !afterSource && item[.definition] == nil && item[.example] == nil {
        item[.definition] = l
      } else {
        append(EntryField.note.rawValue, l)
      }
    }
    flush()
    return entries
  }
}
