import SwiftUI

struct DictionaryQuery: Hashable, Sendable {
  let term: String
  let sources: [String]

  init(_ word: String, sources: [String]) {
    term = word.split(whereSeparator: \.isWhitespace).joined(separator: " ").normal
    self.sources = sources
  }

  fileprivate var key: NSArray { [term] + sources as NSArray }
}

/// The pane can read a hit during its first layout. Only completed searches enter
/// the cache, including genuine misses. An ordered source list is part of the key.
@MainActor
final class DictionaryCache {
  static let shared = DictionaryCache()
  typealias Search = @Sendable (DictionaryQuery) -> [DictionaryLookup]

  private final class Result {
    let hits: [DictionaryLookup]
    init(_ hits: [DictionaryLookup]) { self.hits = hits }
    var cost: Int {
      hits.reduce(0) { total, hit in
        (hit.rows + (hit.focus ?? [])).reduce(total) { $0 + $1.utf8.count }
      }
    }
  }

  // Serialize speculative disk and system-dictionary work. Awaiting the same
  // task from the detail pane promotes it ahead of other visible rows.
  private actor Reader {
    func run(_ query: DictionaryQuery, search: Search) -> [DictionaryLookup] {
      Task.isCancelled ? [] : search(query)
    }
  }

  @MainActor private final class Request {
    var readers = 0
    let task: Task<[DictionaryLookup], Never>
    init(_ task: Task<[DictionaryLookup], Never>) { self.task = task }
  }

  private let reader = Reader()
  private let search: Search
  private let results = NSCache<NSArray, Result>()
  private var pending: [DictionaryQuery: Request] = [:]

  init(search: @escaping Search = { DictionaryLookup.search(term: $0.term, sources: $0.sources) }) {
    self.search = search
    results.countLimit = 128
    results.totalCostLimit = 16 * 1024 * 1024
  }

  func cached(_ query: DictionaryQuery) -> [DictionaryLookup]? {
    results.object(forKey: query.key)?.hits
  }

  func load(_ query: DictionaryQuery, prefetch: Bool = false) async -> [DictionaryLookup] {
    if let hits = cached(query) { return hits }
    guard !Task.isCancelled else { return [] }
    let request: Request
    if let active = pending[query] {
      request = active
    } else {
      let task = Task.detached(priority: prefetch ? .utility : .userInitiated) { [reader, search] in
        await reader.run(query, search: search)
      }
      request = Request(task)
      pending[query] = request
    }
    request.readers += 1
    return await withTaskCancellationHandler {
      let hits = await request.task.value
      if pending[query] === request, !request.task.isCancelled {
        pending[query] = nil
        let result = Result(hits)
        results.setObject(result, forKey: query.key, cost: result.cost)
      }
      return hits
    } onCancel: {
      Task { @MainActor in
        guard self.pending[query] === request else { return }
        request.readers -= 1
        if request.readers == 0 {
          self.pending[query] = nil
          request.task.cancel()
        }
      }
    }
  }
}

private struct DictionaryPrefetch: ViewModifier {
  let word: String
  private struct Identity: Equatable {
    let word: String
    let sources: [String]
    let language: String
    let style: ArticlePreviews.Style?
  }

  @EnvironmentObject private var settings: AppSettings

  func body(content: Content) -> some View {
    let previews = ArticlePreviews.shared
    let id = Identity(
      word: word, sources: settings.dictionaries,
      language: settings.uiLanguage, style: previews.viewport.prefetchStyle)
    return content.task(id: id, priority: .utility) {
      // Skip rows that just pass through while scrolling or typing.
      try? await Task.sleep(for: .milliseconds(90))
      guard !Task.isCancelled else { return }
      let query = DictionaryQuery(word, sources: id.sources)
      let hits = await DictionaryCache.shared.load(query, prefetch: true)
      guard !Task.isCancelled, let style = id.style, style == previews.viewport.style,
        let first = hits.first, let url = first.archive,
        let html = (first.focus ?? first.rows).first
      else { return }
      previews.prepare(ArticlePage(url: url, html: html, term: word))
    }
  }
}

extension View {
  func prefetchDictionary(_ word: String) -> some View {
    modifier(DictionaryPrefetch(word: word))
  }
}
