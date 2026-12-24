import Foundation

/// A valid preview contains the rows to submit. Compute merge targets again at
/// commit so the plan cannot apply an old array offset to a different card.
struct BookImport {
  fileprivate enum Action {
    case merge(book: String, rows: [Entry], folder: URL?)
    case restore(Library)
  }

  fileprivate let action: Action
  let valid: Int
  let matched: Int
  let skipped: Int

  init(_ sheet: SheetData, in library: Library) throws {
    if let backup = sheet.backup {
      guard !backup.isEmpty else { throw Problem(L("没有可导入的词条。", "No entries to import.")) }
      action = .restore(backup)
      valid = backup.entries.count
      matched = 0
      skipped = 0
    } else {
      let rows = try sheet.build()
      guard !rows.isEmpty else { throw Problem(L("没有找到单词。", "No words found.")) }
      action = .merge(book: sheet.name.clean, rows: rows, folder: sheet.sourceFolder)
      valid = rows.count
      matched = library.matchedCount(for: rows)
      skipped = sheet.rows.count - valid
    }
  }
}

extension Store {
  func importBook(_ plan: BookImport, update: Bool, fill: Bool) throws {
    switch plan.action {
    case .restore(let backup):
      if !library.isEmpty { try repository.backup(.restore) }
      try commit(backup)
      resetStudyHistory()
      panel = nil
      if let first = books.first { openBook(first) } else { browse() }
    case .merge(let book, let rows, let folder):
      var next = library
      next.merge(fill ? rows.map(Lexicon.fill) : rows, update: update)
      try commit(next)
      if let folder {
        SourceLinks.remember(folder, for: book, defaults: studyDefaults ?? .standard)
      }
      panel = nil
      openBook(book)
    }
  }

  func openBuiltInBook(_ book: BuiltInBook) throws {
    if !books.contains(book.name) {
      var next = library
      next.entries += book.rows.map { Entry(book: book.name, data: $0) }
      try commit(next)
    }
    panel = nil
    openBook(book.name)
  }
}
