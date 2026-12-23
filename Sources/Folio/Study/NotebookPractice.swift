import Foundation

/// A filtered notebook is a spelling list, not a set of FSRS cards.
/// Keep the current round stable if a rating changes while the answer is visible.
struct NotebookPractice {
  private(set) var cards: [Entry] = []
  private(set) var missed: [Entry] = []
  private var remaining: ArraySlice<Entry>
  private let limit: Int
  var remainingCount: Int { remaining.count }

  init(words: [NotebookWord], entries: [Entry], limit: Int) {
    self.limit = min(100, max(1, limit))
    var wanted = Set(words.map(\.id))
    var context: [String: Entry] = [:]
    for entry in entries {
      if wanted.isEmpty { break }
      let key = entry.word.normal
      if wanted.remove(key) != nil { context[key] = entry }
    }
    remaining = ArraySlice(
      words.map { item in
        // A dictionary headword need not exist in any book. Never insert it while practising.
        let source = context[item.id]
        var data = source?.data ?? [:]
        data["word"] = item.word
        // Notes belong to this exact context, even when another book shares the word.
        return Entry(id: source?.id ?? UUID(), book: source?.book ?? "", data: data)
      })
    nextBatch()
  }

  mutating func recordMiss(at index: Int) {
    missed.append(cards[index])
  }

  mutating func nextBatch() {
    guard !remaining.isEmpty else { return }
    cards = Array(remaining.prefix(limit))
    remaining = remaining.dropFirst(cards.count)
    missed.removeAll()
  }

  mutating func repeatMisses() {
    guard !missed.isEmpty else { return }
    cards = missed
    missed.removeAll()
  }
}
