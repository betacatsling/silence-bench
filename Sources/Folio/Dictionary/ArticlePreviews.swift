import SwiftUI
import WebKit

/// One reusable WebKit view renders only the top of the first dictionary.
/// Never keep a browser process alive per word.
@MainActor
final class ArticlePreviews {
  static let shared = ArticlePreviews()

  struct Style: Equatable {
    var width: CGFloat
    var dark: Bool
  }

  final class Preview {
    let page: ArticlePage
    let style: Style
    let image: NSImage
    let layout: ArticleLayout
    var width: CGFloat { style.width }
    var height: CGFloat { min(layout.height, 360) }

    init(page: ArticlePage, style: Style, image: NSImage, layout: ArticleLayout) {
      self.page = page
      self.style = style
      self.image = image
      self.layout = layout
    }
  }

  @Observable final class Viewport {
    var style: Style?
    var prefetchStyle: Style?
  }
  let viewport = Viewport()
  private var resizeTask: Task<Void, Never>?
  private let images = NSCache<NSArray, Preview>()
  private let renderer = ArticleRenderer()
  private lazy var view = renderer.makeView()
  private var generation = 0
  private var queue: [ArticlePage] = []
  private var active: ArticlePage?
  private var timeout: Task<Void, Never>?

  init() {
    images.countLimit = 28
    images.totalCostLimit = 48 * 1024 * 1024
  }

  // Retire stale images immediately. Only restart the visible rows' WebKit
  // previews once per resize, instead of once per row per window frame.
  func resize(to style: Style) {
    guard viewport.style != style else { return }
    let first = viewport.style == nil
    viewport.style = style
    resizeTask?.cancel()
    queue.removeAll()
    // A page being rendered at the previous width cannot satisfy the new
    // request, even when the word is identical. Retire it before deduplicating.
    if active != nil {
      advance()
      view.stopLoading()
    }
    if first {
      viewport.prefetchStyle = style
      return
    }
    viewport.prefetchStyle = nil
    resizeTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(90))
      guard !Task.isCancelled else { return }
      self?.viewport.prefetchStyle = style
    }
  }

  func cached(_ page: ArticlePage, dark: Bool) -> Preview? {
    guard let preview = images.object(forKey: [page.url, page.term]),
      preview.style == viewport.style, preview.style.dark == dark, preview.page == page
    else { return nil }
    return preview
  }

  func prepare(_ page: ArticlePage) {
    guard let style = viewport.style, style.width > 0, style.width <= 1400,
      cached(page, dark: style.dark) == nil, active != page, !queue.contains(page)
    else { return }
    if queue.count >= 24 { queue.removeFirst() }
    queue.append(page)
    startNext()
  }

  private func startNext() {
    guard active == nil, let style = viewport.style, !queue.isEmpty else { return }
    let page = queue.removeFirst()
    active = page
    generation += 1
    let ticket = generation
    // Different archives may both request folioasset://local/style.css.
    // Do not share a WebKit resource cache across them.
    if let previous = renderer.page, previous.url != page.url {
      view = renderer.makeView()
    }
    view.appearance = NSAppearance(named: style.dark ? .darkAqua : .aqua)
    view.frame = CGRect(x: 0, y: 0, width: style.width, height: 360)
    var layout: ArticleLayout?
    renderer.measured = { layout = $0 }
    renderer.finished = { [weak self] success in
      guard let self else { return }
      guard success, let layout, style == self.viewport.style else {
        self.advance()
        return
      }
      let config = WKSnapshotConfiguration()
      let height = min(360, layout.height)
      config.rect = CGRect(x: 0, y: 0, width: style.width, height: height)
      self.view.takeSnapshot(with: config) { [weak self] image, _ in
        guard let self, self.generation == ticket, self.active != nil else { return }
        if let image, style == self.viewport.style {
          let preview = Preview(page: page, style: style, image: image, layout: layout)
          // WebKit already applies its backing scale to the snapshot.
          let bytes = image.representations.reduce(0) { $0 + $1.pixelsWide * $1.pixelsHigh * 4 }
          self.images.setObject(
            preview, forKey: [page.url, page.term], cost: bytes + page.html.utf8.count)
        }
        self.advance()
      }
    }
    renderer.load(page, in: view)
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      self?.advance()
    }
  }

  private func advance() {
    timeout?.cancel()
    renderer.finished = nil
    renderer.measured = nil
    active = nil
    startNext()
  }
}
