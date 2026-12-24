import Foundation

enum Removal {
  case entry(Entry)
  case book(String)
  case notebook(NotebookWord)
}

extension Store {
  func confirm(_ removal: Removal) {
    switch removal {
    case .entry(let entry): remove(entry)
    case .book(let book): removeBook(book)
    case .notebook(let item): removeNotebookWord(item)
    }
  }

  // Re-read by ID so an old draft cannot overwrite a schedule or bookmark.
  func setNote(_ value: String, for id: UUID) throws {
    guard var entry = entry(id) else {
      throw Problem(L("找不到原词条，无法保存笔记。", "The original entry could not be found."))
    }
    let note = value.clean
    guard entry[.note] != note else { return }
    entry[.note] = note
    try put(entry)
  }

  func star(_ displayed: Entry) {
    guard var latest = entry(displayed.id) else { return }
    latest[.star] = latest.starred ? "0" : "1"
    do { try put(latest) } catch { self.error = error.localizedDescription }
  }

  func renameBook(_ book: String, to input: String) throws {
    let name = input.clean
    guard !name.isEmpty, books.contains(book), !studying, !importingBook else {
      throw Problem(L("无法重命名这本词书。", "Unable to rename this book."))
    }
    guard name != book else { return }
    guard !books.contains(where: { $0 != book && $0.normal == name.normal }) else {
      throw Problem(L("已经有同名词书，请换一个名称。", "A book with this name already exists."))
    }
    var next = library
    for i in next.entries.indices where next.entries[i].book == book { next.entries[i].book = name }
    for i in next.reading.indices where next.reading[i].book == book {
      next.articles?[i].book = name
    }
    try commit(next, renamed: scope.renaming(book, to: name))
    history.rename(book, to: name)
  }

  func removeBook(_ book: String) {
    do {
      try repository.backup(.removal)
      var next = library
      next.entries.removeAll { $0.book == book }
      next.articles?.removeAll { $0.book == book }
      try commit(next)
      if history.location?.scope.book == book { history.reset() }
    } catch { self.error = error.localizedDescription }
  }

  func remove(_ entry: Entry) {
    do {
      var next = library
      next.detachMarks(for: entry)
      next.entries.removeAll { $0.id == entry.id }
      try commit(next)
    } catch { self.error = error.localizedDescription }
  }
}
