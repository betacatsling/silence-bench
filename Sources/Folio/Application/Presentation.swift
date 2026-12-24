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

extension EntryField {
  var title: String { L(labels.chinese, labels.english) }
}

extension Store {
  var selectedWord: String? {
    if reading != nil { return nil }
    if scope == .notebook {
      return notebookSelection.flatMap { library.notebook?[$0]?.word }
    }
    return current?.word
  }

  var studyTitle: String {
    let title = scope.book ?? scope.title
    if !query.clean.isEmpty { return title + L(" · 搜索结果", " · Search results") }
    if let id = vocabularyArticle, let article = article(id) { return article.title }
    if case .group(_, let group) = scope { return group }
    return title
  }

  func openBookCounts(_ expandedBook: String?) -> BookCounts? {
    guard let expandedBook, scope == .book(expandedBook), !studying, reading == nil,
      vocabularyArticle == nil, query.isEmpty, count(.book(expandedBook)) > 0
    else { return nil }
    return bookCounts(expandedBook)
  }

  func speak(_ text: String, accent: String? = nil) {
    voicePlayer.play(text, code: accent ?? settings.accentCode, speed: settings.speed)
  }
}
