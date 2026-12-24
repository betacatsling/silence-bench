import Foundation

extension Store {
  func mark(_ word: String, _ stars: Int, excerpt: NotebookExcerpt? = nil) {
    guard !word.clean.isEmpty, (0...5).contains(stars) else { return }
    let old = library.notebook?[word.normal]
    if stars == 0, let old, old.excerpts?.isEmpty == false {
      pendingRemoval = .notebook(old)
      return
    }
    var item = NotebookWord(word: old?.word ?? word.clean, stars: stars, excerpts: old?.excerpts)
    if let excerpt, stars > 0, item.saved(excerpt) == nil {
      item.excerpts = [excerpt] + (item.excerpts ?? [])
    }
    guard item != old else { return }
    do { try writeNotebook(item) } catch { self.error = error.localizedDescription }
  }

  private func writeNotebook(_ item: NotebookWord) throws {
    try repository.save(item)
    if scope == .notebook { refreshBrowser() } else { objectWillChange.send() }
  }

  func removeNotebookWord(_ item: NotebookWord) {
    guard item == library.notebook?[item.id] else { return }
    do { try writeNotebook(NotebookWord(word: item.word, stars: 0)) } catch {
      self.error = error.localizedDescription
    }
  }

  func addToNotebook(_ word: String, excerpt: NotebookExcerpt? = nil) {
    mark(word, max(1, library.personalStars(word)), excerpt: excerpt)
  }

  func setExcerpt(
    _ word: String, source: NotebookExcerpt, key: WritableKeyPath<NotebookExcerpt, String>,
    text: String
  ) throws {
    guard var item = library.notebook?[word.normal] else {
      throw Problem(L("找不到单词本词条。", "Notebook entry not found."))
    }
    var snippets = item.excerpts ?? []
    if let i = snippets.firstIndex(where: { $0.sameLocation(as: source) }) {
      guard snippets[i][keyPath: key] != text else { return }
      snippets[i][keyPath: key] = text
    } else {
      var added = source
      added[keyPath: key] = text
      snippets.insert(added, at: 0)
    }
    item.excerpts = snippets
    try writeNotebook(item)
  }
}
