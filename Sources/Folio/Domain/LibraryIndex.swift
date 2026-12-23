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

/// Positions and normalized text are rebuilt on structural changes only.
struct LibraryIndex {
  private var positions: [UUID: Int] = [:]
  private var text: [String] = []
  private var membership: [Scope: [Int]] = [:]
  private(set) var books: [String] = []
  private(set) var groups: [String: [String]] = [:]
  private(set) var totals: [Scope: Int] = [:]
  private(set) var nextDue: Date?
  private var dueDates: [Date] = []
  private var cursor = 0

  init(entries: [Entry], now: Date = Date()) {
    positions.reserveCapacity(entries.count)
    text.reserveCapacity(entries.count)
    totals[.all] = entries.count
    for (i, e) in entries.enumerated() {
      positions[e.id] = i
      text.append(Self.fold(e.searchable))
      let book = Scope.book(e.book)
      if totals[book] == nil { books.append(e.book) }
      membership[book, default: []].append(i)
      totals[book, default: 0] += 1
      let name = e["group"]
      if !name.isEmpty {
        let group = Scope.group(e.book, name)
        if totals[group] == nil { groups[e.book, default: []].append(name) }
        membership[group, default: []].append(i)
        totals[group, default: 0] += 1
      }
      if e.starred { totals[.stars, default: 0] += 1 }
      if let due = e.card?.due { dueDates.append(due) }
    }
    dueDates.sort()
    advance(to: now)
  }

  subscript(id: UUID) -> Int? { positions[id] }

  static func fold(_ value: String) -> String {
    value.folding(options: .caseInsensitive, locale: .current).precomposedStringWithCanonicalMapping
  }

  mutating func advance(to now: Date) {
    while cursor > 0 && dueDates[cursor - 1] > now { cursor -= 1 }
    while cursor < dueDates.count && dueDates[cursor] <= now { cursor += 1 }
    totals[.due] = cursor
    nextDue = cursor < dueDates.count ? dueDates[cursor] : nil
  }

  /// A review changes only the due date. A bookmark can also affect searchable text.
  mutating func update(at i: Int, from before: Entry, to after: Entry, now: Date) {
    if before.starred != after.starred { totals[.stars, default: 0] += after.starred ? 1 : -1 }
    if before.data != after.data { text[i] = Self.fold(after.searchable) }
    if before.card?.due != after.card?.due {
      if let old = before.card?.due {
        let j = insertionIndex(old)
        if j < dueDates.count && dueDates[j] == old { dueDates.remove(at: j) }
      }
      if let date = after.card?.due { dueDates.insert(date, at: insertionIndex(date)) }
      cursor = min(cursor, dueDates.count)
    }
    advance(to: now)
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

  func matching(_ entries: [Entry], scope: Scope?, query: String, now: Date) -> [Entry] {
    let key = Self.fold(query.clean)
    func matches(_ i: Int) -> Bool {
      if scope == .stars && !entries[i].starred { return false }
      if scope == .due && !entries[i].due(now) { return false }
      return key.isEmpty || text[i].range(of: key, options: .literal) != nil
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
