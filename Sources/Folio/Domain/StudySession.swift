import FSRS
import Foundation

/// The list a session started from. Reading an article never changes this value.
struct StudySource: Equatable {
  let scope: Scope
  let query: String
  let articleID: UUID?

  /// Chapter practice rolls through the rest of the book. Explicit filters never do.
  func candidates(visible: [Entry], wholeBook: @autoclosure () -> [Entry]) -> [Entry] {
    guard case .group(_, let group) = scope, query.clean.isEmpty, articleID == nil,
      let first = visible.first
    else { return visible }
    let book = wholeBook()
    guard let pivot = book.firstIndex(where: { $0.id == first.id }) else { return visible }
    return visible + book[pivot...].filter { $0[.group] != group } + book[..<pivot]
  }
}

/// Keep legacy keys readable, including the old notebook practice location.
struct StudyLocation: Codable {
  let scope: Scope
  let query: String
  let filter: Int
  let id: UUID
  let notebookWord: String?
  let active: Bool
  var articleID: UUID?

  var source: StudySource { StudySource(scope: scope, query: query, articleID: articleID) }
}

/// An answer, its undo checkpoint and the cursor move together. A thrown write
/// leaves the current face, cursor and previous checkpoint intact.
struct StudySession {
  let id = UUID()
  let source: StudySource
  private var stream: StudyStream
  private var previous: (stream: StudyStream, card: Card?, scheduled: Bool)?
  private(set) var revealed = false
  var currentID: UUID { stream.id }
  var position: Int { stream.position }
  var canUndo: Bool { previous != nil }

  init?(
    source: StudySource, visible: [Entry], wholeBook: @autoclosure () -> [Entry],
    resume: StudyLocation?, now: Date
  ) {
    guard let book = source.scope.book, !visible.isEmpty else { return nil }
    let candidates = source.candidates(visible: visible, wholeBook: wholeBook())
    guard candidates.allSatisfy({ $0.book == book }) else { return nil }
    var cursor = resume?.source == source ? resume?.id : nil
    if cursor == nil, case .group = source.scope {
      cursor =
        visible.filter { $0.due(now) }.min {
          ($0.card?.due ?? .distantFuture) < ($1.card?.due ?? .distantFuture)
        }?.id
    }
    guard let stream = StudyStream(entries: candidates, now: now, resume: cursor) else {
      return nil
    }
    self.source = source
    self.stream = stream
  }

  func location(active: Bool) -> StudyLocation {
    StudyLocation(
      scope: source.scope, query: source.query, filter: 0, id: currentID,
      notebookWord: nil, active: active, articleID: source.articleID)
  }

  mutating func reveal() { revealed = true }
  mutating func hide() { revealed = false }

  mutating func answer(
    _ grade: Rating, entry: Entry, at date: Date,
    save: (Entry) throws -> Void
  ) throws {
    guard revealed, entry.id == currentID else { return }
    // Early retries do not change FSRS dates or repetitions.
    let scheduled = entry.card == nil || entry.due(date)
    var updated = entry
    if scheduled {
      updated = try StudyPlan.review(entry, grade: grade, at: date)
      try save(updated)
    }
    previous = (stream, entry.card, scheduled)
    stream.advance(after: updated, missed: grade == .again, now: date)
    revealed = false
  }

  mutating func undo(entry: (UUID) -> Entry?, save: (Entry) throws -> Void) throws {
    guard let previous else { return }
    if previous.scheduled {
      // Restore only the schedule, preserving any subsequent edits.
      guard var latest = entry(previous.stream.id) else { return }
      latest.card = previous.card
      try save(latest)
    }
    stream = previous.stream
    self.previous = nil
    revealed = true
  }
}
