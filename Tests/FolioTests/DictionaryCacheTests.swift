import Synchronization
import WebKit
import XCTest

@testable import Folio

final class DictionaryCacheTests: XCTestCase {
  @MainActor
  func testPrefetchIsAvailableSynchronouslyAndRespectsSourceOrder() async {
    let calls = Mutex(0)
    let cache = DictionaryCache { query in
      calls.withLock { $0 += 1 }
      return query.sources.map {
        DictionaryLookup(
          source: $0, head: "bay", rows: ["complete"], archive: nil,
          match: .phrase, focus: ["focused"])
      }
    }
    let query = DictionaryQuery(" At   Bay ", sources: ["A", "B"])
    let equivalent = DictionaryQuery("at bay", sources: ["A", "B"])
    XCTAssertNil(cache.cached(query))
    _ = await cache.load(query, prefetch: true)
    XCTAssertEqual(cache.cached(equivalent)?.first?.focus, ["focused"])
    XCTAssertEqual(cache.cached(equivalent)?.first?.rows, ["complete"])
    let hits = await cache.load(equivalent)
    XCTAssertEqual(hits.map(\.source), ["A", "B"])
    XCTAssertEqual(calls.withLock { $0 }, 1)
    XCTAssertNil(cache.cached(DictionaryQuery("at bay", sources: ["B", "A"])))
    XCTAssertNil(cache.cached(DictionaryQuery("at bay", sources: ["A", "B", "C"])))
    XCTAssertNil(cache.cached(DictionaryQuery("bay", sources: ["A", "B"])))
  }

  @MainActor
  func testConcurrentSearchSharesWorkAndCachesGenuineMisses() async {
    let calls = Mutex(0)
    let cache = DictionaryCache { _ in
      calls.withLock { $0 += 1 }
      Thread.sleep(forTimeInterval: 0.03)
      return []
    }
    let query = DictionaryQuery("absent", sources: ["A"])
    let background = Task { await cache.load(query, prefetch: true) }
    while calls.withLock({ $0 }) == 0 { await Task.yield() }
    Task { @MainActor in background.cancel() }
    _ = await cache.load(query)
    XCTAssertEqual(cache.cached(query)?.count, 0)
    XCTAssertEqual(calls.withLock { $0 }, 1)
  }

  @MainActor
  func testCancelledLastReaderDoesNotCachePartialResults() async {
    let started = Mutex(false)
    let cache = DictionaryCache { _ in
      started.withLock { $0 = true }
      for _ in 0..<1000 where !Task.isCancelled { Thread.sleep(forTimeInterval: 0.001) }
      return []
    }
    let query = DictionaryQuery("cancel", sources: ["A"])
    let work = Task { await cache.load(query, prefetch: true) }
    while !started.withLock({ $0 }) { await Task.yield() }
    work.cancel()
    _ = await work.value
    XCTAssertNil(cache.cached(query))
  }

  @MainActor
  func testRapidResizePrefetchesOnlyTheSettledWidth() async throws {
    let cache = ArticlePreviews()
    let start = ArticlePreviews.Style(width: 500, dark: false)
    cache.resize(to: start)
    XCTAssertEqual(cache.viewport.prefetchStyle, start)
    for width: CGFloat in [320, 680, 420, 550, 500] {
      let style = ArticlePreviews.Style(width: width, dark: false)
      cache.resize(to: style)
      XCTAssertEqual(cache.viewport.style, style)
      XCTAssertNil(cache.viewport.prefetchStyle)
    }
    for _ in 0..<50 where cache.viewport.prefetchStyle == nil {
      try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertEqual(cache.viewport.prefetchStyle, start)
  }

  @MainActor
  func testArticlePreviewMatchesOnlyItsPageAndAppearance() async throws {
    let cache = ArticlePreviews()
    cache.viewport.style = .init(width: 500, dark: false)
    let url = URL(filePath: "/tmp/test.sqlite")
    let page = ArticlePage(url: url, html: "<p>first word</p>", term: "first")
    let second = ArticlePage(
      url: url, html: "<div style='height:180px'>second word</div>", term: "second")
    cache.prepare(page)
    cache.prepare(second)
    for _ in 0..<150 where cache.cached(second, dark: false) == nil {
      try await Task.sleep(for: .milliseconds(20))
    }
    let first = try XCTUnwrap(cache.cached(page, dark: false))
    let next = try XCTUnwrap(cache.cached(second, dark: false))
    XCTAssertLessThan(first.layout.height, next.layout.height)
    XCTAssertNil(cache.cached(page, dark: true))
    XCTAssertNil(cache.cached(ArticlePage(url: url, html: "other", term: "first"), dark: false))
    cache.viewport.style?.width = 400
    XCTAssertNil(cache.cached(page, dark: false))
  }

  @MainActor
  func testInteractiveArticleRetainsEntryLinksAndBlocksPageScripts() async throws {
    let renderer = ArticleRenderer()
    let view = renderer.makeView()
    view.frame = CGRect(x: 0, y: 0, width: 500, height: 250)
    var destination: String?
    var complete: Bool?
    renderer.finished = { complete = $0 }
    renderer.follow = { destination = $0 }
    let html = """
      <a href="entry://other_word#sense">other</a>
      <script>document.body.textContent = "should never run"</script>
      """
    renderer.load(
      ArticlePage(url: URL(filePath: "/tmp/example.sqlite"), html: html, term: "test"), in: view)
    for _ in 0..<150 where complete == nil { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertEqual(complete, true)
    let label = try await view.callAsyncJavaScript(
      "const link = document.querySelector('a'); link.click(); return link.textContent;",
      arguments: [:], in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(label as? String, "other")
    for _ in 0..<50 where destination == nil { try await Task.sleep(for: .milliseconds(20)) }
    XCTAssertEqual(destination, "other word")
  }

  @MainActor func testInFlightPageCanBeRequestedAtANewWidth() async throws {
    let cache = ArticlePreviews()
    let page = ArticlePage(
      url: URL(filePath: "/tmp/resize.sqlite"), html: "<p>word</p>", term: "word")
    cache.resize(to: .init(width: 500, dark: false))
    cache.prepare(page)
    // A request in flight for the same word does not cover a different layout.
    cache.resize(to: .init(width: 390, dark: true))
    cache.prepare(page)
    for _ in 0..<150 where cache.cached(page, dark: true) == nil {
      try await Task.sleep(for: .milliseconds(20))
    }
    XCTAssertEqual(cache.cached(page, dark: true)?.width, 390)
    XCTAssertNil(cache.cached(page, dark: false))
  }
}
