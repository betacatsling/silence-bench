import Combine
import Foundation

/// Only the list preview and the editor observe keystrokes. The library and its
/// search index see one complete entry on Save, never a partially typed word.
@MainActor
final class WordDraft: ObservableObject {
  struct Field: Identifiable {
    let id = UUID()
    var name: String
    var value: String
  }

  let original: Entry?
  private let personal: Set<String>
  @Published var entry: Entry
  @Published var fields: [Field]
  @Published var message = ""
  var initialField: String?

  init(_ card: Entry, creating: Bool = false, source: NotebookExcerpt? = nil) {
    var entry = card
    if let source {
      entry[.meaning] = source.meaning
      entry[.note] = source.note
    }
    personal = Set([EntryField.meaning, .note].filter { entry[$0] != card[$0] }.map(\.rawValue))
    original = creating ? nil : entry
    self.entry = entry
    fields = entry.customKeys.map { Field(name: $0, value: entry[$0]) }
  }

  // Once a personal annotation differs from the card, edit that copy alone.
  var annotationChanges: [String: String] {
    var changes: [String: String] = [:]
    for key in personal where original?[key] != entry[key] { changes[key] = entry[key] }
    return changes
  }

  var fieldError: String? {
    var used = Set<String>()
    for field in fields {
      let key = field.name.clean
      if key.isEmpty {
        if field.value.clean.isEmpty { continue }
        return L("请给自定义字段命名。", "Name the custom field.")
      }
      if key == Entry.sourcePathKey || EntryField(rawValue: key) != nil
        || EntryField.allCases.contains(where: { $0.labels.chinese == key })
        || !used.insert(key.normal).inserted
      {
        return L("字段名「\(key)」已被使用。", "The field name “\(key)” is in use.")
      }
    }
    return nil
  }

  var canSave: Bool { !entry.word.clean.isEmpty && !entry.book.clean.isEmpty && fieldError == nil }

  func resolved(latest: Entry?) throws -> Entry {
    guard canSave else {
      throw Problem(fieldError ?? L("请填写单词和词书。", "Enter a word and a book."))
    }
    var result = entry
    result.book = entry.book.clean
    result[.word] = entry.word.clean
    for key in entry.customKeys { result[key] = "" }
    for field in fields where !field.name.clean.isEmpty { result[field.name.clean] = field.value }

    // A parked draft may outlive a review, an inline note edit or a deletion.
    guard let original else { return result }
    guard var current = latest, current.id == original.id else {
      throw Problem(L("找不到原词条。", "The original entry could not be found."))
    }
    if result.book != original.book { current.book = result.book }
    for key in Set(original.data.keys).union(result.data.keys)
    where !personal.contains(key) && original[key] != result[key] {
      current[key] = result[key]
    }
    return current
  }
}

extension Entry {
  var customKeys: [String] { extra.filter { $0 != Self.sourcePathKey } }
}

extension Store {
  var activeWordDraft: WordDraft? {
    guard !studying, reading == nil else { return nil }
    if scope == .notebook {
      if showingNewWord { return newWordDraft }
      guard let key = notebookSelection else { return nil }
      return library.notebook?[key]?.excerpts?.lazy.compactMap { source in
        source.articleID == nil ? source.entryID.flatMap { self.wordEdits[$0] } : nil
      }.first
    }
    return selection.flatMap { wordEdits[$0] }
  }

  func new(_ word: String = "") {
    guard panel == nil else { return }
    if newWordDraft == nil {
      var entry = Entry(book: scope.book ?? "我的生词", data: [:])
      entry[.word] = word
      if case .group(_, let group) = scope { entry[.group] = group }
      newWordDraft = WordDraft(entry, creating: true)
    }
    selectLibraryScope(.notebook)
    showingNewWord = true
  }

  func editWord(_ entry: Entry, focusing key: String? = nil) {
    guard !studying, let latest = self.entry(entry.id) else { return }
    if wordEdits[entry.id] == nil {
      let source =
        scope == .notebook ? library.notebook?[latest.word.normal]?.saved(.from(latest)) : nil
      wordEdits[entry.id] = WordDraft(latest, source: source)
    }
    wordEdits[entry.id]?.initialField = key
  }

  func dismissWordDraft(_ draft: WordDraft) {
    if draft === newWordDraft {
      showingNewWord = false
      newWordDraft = nil
    } else {
      wordEdits[draft.entry.id] = nil
    }
  }

  func saveWordDraft(_ draft: WordDraft) throws {
    guard draft === activeWordDraft else { return }
    let latest = entry(draft.entry.id)
    let saved = try draft.resolved(latest: latest)
    let inNotebook = scope == .notebook
    let changes = library.notebookChanges(
      from: latest, to: saved, annotations: draft.annotationChanges)
    if changes.isEmpty && !draft.annotationChanges.isEmpty
      && library.notebook?[saved.word.normal]?.saved(.from(saved)) == nil
    {
      throw Problem(L("找不到原来的单词本笔记。", "The original notebook note could not be found."))
    }
    try put(saved, notebookChanges: changes)
    dismissWordDraft(draft)
    if inNotebook {
      if !marked.contains(where: { $0.id == saved.word.normal }) {
        query = ""
        notebookFilter = 0
      }
      notebookSelection = saved.word.normal
    } else {
      selectSavedEntry(saved)
    }
  }
}

extension Library {
  /// Keep a card's own saved passage with it when correcting a spelling. Other
  /// senses, independent notebook annotations and article quotes stay intact.
  func notebookChanges(from old: Entry?, to entry: Entry, annotations: [String: String])
    -> [NotebookWord]
  {
    let key = entry.word.normal
    let destination = notebook?[key]
    var source = NotebookExcerpt.from(entry)
    var changes = [NotebookWord]()
    var stars = 1
    if let old {
      guard let item = notebook?[old.word.normal], var snippets = item.excerpts,
        let index = snippets.firstIndex(where: { $0.articleID == nil && $0.entryID == old.id })
      else { return [] }
      let previous = snippets[index]
      source.id = previous.id
      if previous.note != old[.note] { source.note = previous.note }
      if previous.meaning != old[.meaning] { source.meaning = previous.meaning }
      if let note = annotations[.note] { source.note = note }
      if let meaning = annotations[.meaning] { source.meaning = meaning }
      if item.id == key {
        snippets[index] = source
        let updated = NotebookWord(word: entry.word, stars: item.stars, excerpts: snippets)
        return updated == item ? [] : [updated]
      }
      stars = item.stars
      snippets.remove(at: index)
      changes.append(
        NotebookWord(word: item.word, stars: snippets.isEmpty ? 0 : stars, excerpts: snippets))
    }
    changes.append(
      NotebookWord(
        word: destination?.word ?? entry.word, stars: destination?.stars ?? stars,
        excerpts: [source] + (destination?.excerpts ?? [])))
    return changes
  }
}
