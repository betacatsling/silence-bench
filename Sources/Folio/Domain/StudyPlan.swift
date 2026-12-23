import FSRS
import Foundation

enum StudyPlan {
  private static let algorithm = FSRS(parameters: .init(w: FSRSDefaults.defaultWv6))

  static func review(_ entry: Entry, grade: Rating, at now: Date) throws -> Entry {
    var changed = entry
    changed.card = try algorithm.next(card: entry.card ?? Card(due: now), now: now, grade: grade)
      .card
    return changed
  }
}

/// Stable membership, dynamic order. Only answering a card can move the cursor.
/// Short retries are local practice until the card's actual FSRS due date.
struct StudyStream {
  private struct Item {
    let id: UUID
    var due: Date?
    var last: Int?
    var retry = false
  }

  private var items: [Item]
  private let dueOnly: Bool
  private var sinceNew = 0
  private var consecutiveRetries = 0
  private(set) var position = 0
  private(set) var cursor = 0
  var id: UUID { items[cursor].id }

  init?(entries: [Entry], now: Date, dueOnly: Bool = false, resume: UUID? = nil) {
    guard !entries.isEmpty else { return nil }
    self.dueOnly = dueOnly
    items = entries.map { Item(id: $0.id, due: $0.card?.due) }
    if let resume, let i = items.firstIndex(where: { $0.id == resume }),
      !dueOnly || entries[i].due(now)
    {
      cursor = i
    } else if let first = next(at: now) {
      cursor = first
    } else {
      return nil
    }
  }

  mutating func advance(after entry: Entry, missed: Bool, now: Date) {
    let fresh = items[cursor].due == nil && items[cursor].last == nil
    sinceNew = fresh ? 0 : sinceNew + 1
    consecutiveRetries = items[cursor].retry ? consecutiveRetries + 1 : 0
    position += 1
    items[cursor].due = entry.card?.due
    items[cursor].last = position
    items[cursor].retry = missed
    // A single-word selection stays usable even while its next review is in the future.
    cursor = next(at: now) ?? cursor
  }

  private func next(at now: Date) -> Int? {
    var retry: (index: Int, last: Int)?
    var due: (index: Int, date: Date)?
    var fresh: Int?
    var practice: (index: Int, last: Int)?
    for i in items.indices {
      let item = items[i]
      let elapsed = item.last.map { position - $0 }
      if elapsed == 0 { continue }
      let ready = item.due.map { $0 <= now } ?? false
      if dueOnly && !ready && item.last == nil { continue }

      if let last = item.last, position - last >= 2, item.retry,
        last < (retry?.last ?? .max)
      {
        retry = (i, last)
      }
      if let date = item.due, ready, date < (due?.date ?? .distantFuture) { due = (i, date) }
      if !dueOnly && item.due == nil && item.last == nil && fresh == nil { fresh = i }

      // Once there are no pending cards, practise least recently seen words
      // without pulling future reviews forward or repeatedly showing a small subset.
      let last = item.last ?? -1
      if last < (practice?.last ?? .max) { practice = (i, last) }
    }
    if let fresh, sinceNew >= 4 { return fresh }
    if let retry, consecutiveRetries < 2 { return retry.index }
    if let fresh, sinceNew > 0 { return fresh }
    return due?.index ?? fresh ?? practice?.index
  }
}

/// The foreground card is independent of the selected row in the library.
struct StudyLocation: Codable {
  let scope: Scope
  let query: String
  let filter: Int
  let id: UUID
  let notebookWord: String?
  let active: Bool
}
