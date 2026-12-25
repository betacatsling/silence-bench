import Foundation

enum Scope: Hashable, Codable {
  case all, due, stars, notebook
  case book(String)
  case group(String, String)
  var book: String? {
    switch self {
    case .book(let b), .group(let b, _): b
    default: nil
    }
  }
}

struct BookCounts: Equatable {
  var mastered = 0
  var due = 0
}

// A word can be due for maintenance without losing its review-stage status.
private struct BookSchedule {
  var counts = BookCounts()
  var dueDates: [Date] = []
  var nextDue: Date? { counts.due < dueDates.count ? dueDates[counts.due] : nil }

  mutating func advance(to now: Date) {
    while counts.due > 0 && dueDates[counts.due - 1] > now { counts.due -= 1 }
    while counts.due < dueDates.count && dueDates[counts.due] <= now { counts.due += 1 }
  }

  mutating func update(from before: Entry, to after: Entry) {
    if before.card?.state == .review { counts.mastered -= 1 }
    if after.card?.state == .review { counts.mastered += 1 }
    if before.card?.due != after.card?.due {
      if let old = before.card?.due {
        let j = insertionIndex(old)
        if j < dueDates.count && dueDates[j] == old { dueDates.remove(at: j) }
      }
      if let date = after.card?.due { dueDates.insert(date, at: insertionIndex(date)) }
      counts.due = min(counts.due, dueDates.count)
    }
  }

  private func insertionIndex(_ date: Date) -> Int {
    var low = 0
    var high = dueDates.count
    while low < high {
      let middle = low + (high - low) / 2
      if dueDates[middle] < date { low = middle + 1 } else { high = middle }
    }
    return low
  }

}

/// Positions and normalized text are rebuilt on structural changes only.
struct LibraryIndex {
  private var positions: [UUID: Int] = [:]
  private var text: [Data] = []
  private var spellings: [String: [Int]] = [:]
  private var membership: [Scope: [Int]] = [:]
  private(set) var books: [String] = []
  private(set) var groups: [String: [String]] = [:]
  private(set) var totals: [Scope: Int] = [:]
  private(set) var nextDue: Date?
  private var schedules: [String: BookSchedule] = [:]

  init(entries: [Entry], now: Date = Date()) {
    positions.reserveCapacity(entries.count)
    text.reserveCapacity(entries.count)
    totals[.all] = entries.count
    spellings.reserveCapacity(entries.count)
    totals[.stars] = 0
    for entry in entries { record(entry) }
    for book in books { schedules[book]?.dueDates.sort() }
    advance(to: now)
  }

  // The same membership and search rules apply to an import and a single new card.
  private mutating func record(_ entry: Entry) {
    let position = text.count
    positions[entry.id] = position
    text.append(Self.fold(entry.searchable))
    spellings[entry.word.normal, default: []].append(position)
    let book = Scope.book(entry.book)
    if totals[book] == nil { books.append(entry.book) }
    membership[book, default: []].append(position)
    totals[book, default: 0] += 1
    let name = entry[.group]
    if !name.isEmpty {
      let group = Scope.group(entry.book, name)
      if totals[group] == nil { groups[entry.book, default: []].append(name) }
      membership[group, default: []].append(position)
      totals[group, default: 0] += 1
    }
    if entry.starred { totals[.stars, default: 0] += 1 }
    if let card = entry.card {
      schedules[entry.book, default: BookSchedule()].dueDates.append(card.due)
      if card.state == .review { schedules[entry.book]?.counts.mastered += 1 }
    }
  }

  mutating func append(_ entry: Entry, now: Date) {
    record(entry)
    totals[.all] = text.count
    if entry.card != nil { schedules[entry.book]?.dueDates.sort() }
    advance(to: now)
  }

  func uniqueEntry(_ word: String, book: String, in entries: [Entry]) -> Entry? {
    guard let indices = spellings[word.normal] else { return nil }
    var match: Entry?
    for i in indices where entries[i].book == book {
      if match != nil { return nil }
      match = entries[i]
    }
    return match
  }

  subscript(id: UUID) -> Int? { positions[id] }

  // Fold and normalize both sides once. A literal UTF-8 search then needs no
  // per-row conversion to NSString or character-index calculation.
  static func fold(_ value: String) -> Data {
    let folded = value.folding(options: .caseInsensitive, locale: .current)
    return Data(folded.precomposedStringWithCanonicalMapping.utf8)
  }

  func bookCounts(_ book: String) -> BookCounts {
    schedules[book]?.counts ?? BookCounts()
  }

  mutating func advance(to now: Date) {
    var due = 0
    nextDue = nil
    for book in books {
      schedules[book]?.advance(to: now)
      guard let schedule = schedules[book] else { continue }
      due += schedule.counts.due
      if let date = schedule.nextDue { nextDue = min(nextDue ?? date, date) }
    }
    totals[.due] = due
  }

  mutating func update(at i: Int, from before: Entry, to after: Entry, now: Date) {
    if before.starred != after.starred { totals[.stars, default: 0] += after.starred ? 1 : -1 }
    if before.data != after.data {
      text[i] = Self.fold(after.searchable)
      if before.word != after.word {
        let key = before.word.normal
        spellings[key]?.removeAll { $0 == i }
        if spellings[key]?.isEmpty == true { spellings[key] = nil }
        spellings[after.word.normal, default: []].append(i)
      }
    }
    if before.card != after.card {
      schedules[after.book, default: BookSchedule()].update(from: before, to: after)
    }
    advance(to: now)
  }

  func matches(_ position: Int, foldedQuery key: Data) -> Bool {
    key.isEmpty || text[position].range(of: key) != nil
  }

  func matching(_ entries: [Entry], scope: Scope?, query: String, now: Date) -> [Entry] {
    let key = Self.fold(query.clean)
    func matches(_ i: Int) -> Bool {
      if scope == .stars && !entries[i].starred { return false }
      if scope == .due && !entries[i].due(now) { return false }
      return self.matches(i, foldedQuery: key)
    }
    switch scope {
    case .notebook: return []
    case .book, .group:
      guard let scope, let indices = membership[scope] else { return [] }
      if indices.count == entries.count && key.isEmpty { return entries }
      return indices.compactMap { matches($0) ? entries[$0] : nil }
    default:
      if key.isEmpty && (scope == nil || scope == .all) { return entries }
      return entries.indices.compactMap { matches($0) ? entries[$0] : nil }
    }
  }
}
