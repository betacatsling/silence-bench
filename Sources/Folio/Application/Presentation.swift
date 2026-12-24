import SwiftUI

extension Scope {
  var title: String {
    switch self {
    case .all: L("全部单词", "All Words")
    case .due: L("到期复习", "Due for Review")
    case .stars: L("收藏单词", "Bookmarks")
    case .notebook: L("单词本", "Notebook")
    case .book(let b): b
    case .group(_, let g): g
    }
  }
}

extension BookCounts {
  var summary: String {
    L(
      "已掌握 \(mastered.formatted()) · 待复习 \(due.formatted())",
      "\(mastered.formatted()) mastered · \(due.formatted()) due")
  }
}

enum Panel: Identifiable {
  case rename(String)
  case create(Entry)
  case load(SheetData)
  case catalog
  var id: String {
    switch self {
    case .rename: "rename"
    case .create: "create"
    case .load: "load"
    case .catalog: "catalog"
    }
  }
}
let accent = Color(
  nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.30, green: 0.83, blue: 0.79, alpha: 1)
      : NSColor(srgbRed: 0.02, green: 0.42, blue: 0.43, alpha: 1)
  })
func fieldTitle(_ i: Int) -> String {
  L(
    labels[i],
    [
      "Word", "Meaning", "Example", "Translation", "Scene", "Note", "Chapter", "Phonetics",
      "Part of speech", "English definition", "Source", "Tags", "Bookmark",
    ][i])
}
