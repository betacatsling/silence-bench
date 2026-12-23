import FSRS
import Foundation

enum StudyPlan {
  private static let algorithm = FSRS(parameters: .init(w: FSRSDefaults.defaultWv6))

  static func queue(from entries: [Entry], now: Date, limit: Int) -> [UUID] {
    let count = max(1, min(limit, 100))
    var due: [(id: UUID, date: Date)] = []
    var fresh: [UUID] = []
    for entry in entries {
      if let card = entry.card {
        if card.due <= now { due.append((entry.id, card.due)) }
      } else if fresh.count < count {
        fresh.append(entry.id)
      }
    }
    due.sort { $0.date < $1.date }
    return due.prefix(count).map(\.id) + fresh.prefix(max(0, count - due.count))
  }

  static func review(_ entry: Entry, grade: Rating, at now: Date) throws -> Entry {
    var changed = entry
    changed.card = try algorithm.next(card: entry.card ?? Card(due: now), now: now, grade: grade)
      .card
    return changed
  }
}
