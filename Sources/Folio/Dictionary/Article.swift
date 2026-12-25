import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct ArticleHeading: Equatable {
  var pronunciation = ""
  var partOfSpeech = ""
}

struct Article<Heading: View>: View {
  let url: URL
  let bodyHTML: String
  let term: String
  let usesPreview: Bool
  let follow: (String) -> Void
  @ViewBuilder let heading: (ArticleHeading) -> Heading
  @Environment(\.colorScheme) private var scheme
  @LocalState private var layout: ArticleLayout?
  @LocalState private var painted = false

  var body: some View {
    let page = ArticlePage(url: url, html: bodyHTML, term: term)
    let preview =
      painted || !usesPreview ? nil : ArticlePreviews.shared.cached(page, dark: scheme == .dark)
    let metrics = layout ?? preview?.layout ?? ArticleLayout()
    heading(metrics.info)
    ArticleWeb(page: page, follow: follow, layout: $layout, painted: $painted)
      .frame(maxWidth: .infinity).frame(height: metrics.height)
      .opacity(preview == nil ? 1 : 0)
      .overlay(alignment: .topLeading) {
        if let preview {
          Image(nsImage: preview.image).resizable()
            .frame(width: preview.width, height: preview.height)
            .accessibilityHidden(true).allowsHitTesting(false)
        }
      }.clipped()
  }
}

struct ArticlePage: Equatable {
  let url: URL
  let html: String
  let term: String
  let english = interfaceLanguage == "en"
}

struct ArticleLayout: Equatable {
  var height: CGFloat = 140
  var info = ArticleHeading()
}

// The dictionary is laid out at its full height inside the page's ScrollView.
// WebKit still consumes scroll-wheel events even when the DOM has overflow hidden.
final class InlineArticleView: WKWebView {
  override func scrollWheel(with event: NSEvent) {
    if let outer = enclosingScrollView {
      outer.scrollWheel(with: event)
    } else {
      super.scrollWheel(with: event)
    }
  }
}

private struct ArticleWeb: NSViewRepresentable {
  let page: ArticlePage
  let follow: (String) -> Void
  @Binding var layout: ArticleLayout?
  @Binding var painted: Bool

  func makeCoordinator() -> ArticleRenderer { ArticleRenderer() }
  func makeNSView(context: Context) -> WKWebView { context.coordinator.makeView() }

  func updateNSView(_ view: WKWebView, context: Context) {
    let renderer = context.coordinator
    renderer.follow = follow
    renderer.measured = { if layout != $0 { layout = $0 } }
    renderer.painted = { painted = true }
    if renderer.page != page { renderer.load(page, in: view) }
  }

  static func dismantleNSView(_ v: WKWebView, coordinator: ArticleRenderer) {
    v.stopLoading()
    v.configuration.userContentController.removeScriptMessageHandler(
      forName: "measure", contentWorld: .defaultClient)
    coordinator.player?.stop()
    coordinator.follow = nil
    coordinator.painted = nil
    coordinator.measured = nil
  }
}

/// The offscreen preview and the interactive page use the same stylesheet,
/// isolated script, local-only resource handler and navigation policy.
@MainActor
final class ArticleRenderer: NSObject, WKURLSchemeHandler, WKScriptMessageHandler,
  WKNavigationDelegate
{
  private(set) var page: ArticlePage?
  private var generation = 0
  var player: AVAudioPlayer?
  var follow: ((String) -> Void)?
  var measured: ((ArticleLayout) -> Void)?
  var painted: (() -> Void)?
  var finished: ((Bool) -> Void)?

  private static let styles =
    Bundle.main.url(forResource: "Article", withExtension: "css")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
  private static let reader =
    Bundle.main.url(forResource: "Article", withExtension: "js")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

  func makeView() -> WKWebView {
    let c = WKWebViewConfiguration()
    c.websiteDataStore = .nonPersistent()
    c.defaultWebpagePreferences.allowsContentJavaScript = false
    c.mediaTypesRequiringUserActionForPlayback = .all
    c.setURLSchemeHandler(self, forURLScheme: "folioasset")
    let controller = c.userContentController
    controller.add(self, contentWorld: .defaultClient, name: "measure")
    let web = InlineArticleView(frame: .zero, configuration: c)
    web.setValue(false, forKey: "drawsBackground")
    web.navigationDelegate = self
    return web
  }

  func load(_ article: ArticlePage, in view: WKWebView) {
    page = article
    generation += 1
    let html = article.html
    let controller = view.configuration.userContentController
    controller.removeAllUserScripts()
    // Only our own code runs, in WebKit's isolated client world. Imported scripts stay disabled.
    let key =
      (try? JSONEncoder().encode(article.term)).map { String(decoding: $0, as: UTF8.self) }
      ?? "\"\""
    let measure = """
      \(Self.reader)
      let heading = {};
      try { heading = styleArticle(\(key), \(article.english)); }
      catch (error) { console.warn("Dictionary layout", error); }
      let previousHeight = 0;
      const measure = () => {
        const body = document.body;
        const height = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight));
        if (height > 0 && height !== previousHeight) {
          previousHeight = height;
          window.webkit.messageHandlers.measure.postMessage({generation: \(generation), height, ...heading});
        }
      };
      new ResizeObserver(measure).observe(document.body);
      window.addEventListener('load', measure);
      measure();
      requestAnimationFrame(() => requestAnimationFrame(() => {
        window.webkit.messageHandlers.measure.postMessage({generation: \(generation), painted: true});
      }));
      """
    controller.addUserScript(
      WKUserScript(
        source: measure, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
    let css = Self.styles
    let content =
      html.contains("<")
      ? html
      : "<div style='white-space:pre-wrap'>" + html.replacingOccurrences(of: "&", with: "&amp;")
        + "</div>"
    let page = """
      <!DOCTYPE html><html><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; base-uri 'none'; form-action 'none'; style-src 'unsafe-inline' folioasset:; img-src data: folioasset:; font-src data: folioasset:; media-src folioasset:;">
      <meta name="color-scheme" content="light dark"></head><body>
      \(content)
      <style>\(css)</style></body></html>
      """
    navigation = view.loadHTMLString(page, baseURL: URL(string: "folioasset://local/"))
  }

  private var navigation: WKNavigation?
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    if self.navigation === navigation { finished?(true) }
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    if self.navigation === navigation { finished?(false) }
  }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    if self.navigation === navigation { finished?(false) }
  }

  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame, let data = message.body as? [String: Any],
      data["generation"] as? Int == generation
    else { return }
    if data["painted"] as? Bool == true {
      painted?()
      return
    }
    guard let h = data["height"] as? Double,
      h.isFinite, h > 0
    else { return }
    let info = ArticleHeading(
      pronunciation: data["pronunciation"] as? String ?? "",
      partOfSpeech: data["partOfSpeech"] as? String ?? "")
    let height = CGFloat(min(120000, ceil(h) + 6))
    measured?(ArticleLayout(height: height, info: info))
  }
  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    guard let page, let u = task.request.url, u.host == "local",
      let data = Reference.resource(u.path(percentEncoded: false), in: page.url)
    else {
      task.didFailWithError(URLError(.fileDoesNotExist))
      return
    }
    let type =
      UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    task.didReceive(
      URLResponse(
        url: u, mimeType: type, expectedContentLength: data.count, textEncodingName: nil))
    task.didReceive(data)
    task.didFinish()
  }
  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
  ) {
    guard let u = action.request.url else {
      decisionHandler(.cancel)
      return
    }
    if action.navigationType == .other
      && (u.absoluteString == "about:blank" || u.absoluteString == "folioasset://local/")
    {
      decisionHandler(.allow)
      return
    }
    decisionHandler(.cancel)
    guard let page, action.navigationType == .linkActivated else { return }
    let key =
      String(u.absoluteString.dropFirst((u.scheme?.count ?? 0) + 1)).trimmingCharacters(
        in: CharacterSet(charactersIn: "/")
      ).removingPercentEncoding ?? ""
    if u.scheme == "entry" {
      follow?(key.components(separatedBy: "#")[0].replacingOccurrences(of: "_", with: " "))
    } else if u.scheme == "sound"
      || (u.scheme == "folioasset"
        && ["wav", "mp3", "m4a", "aac"].contains(u.pathExtension.lowercased()))
    {
      let path = u.scheme == "sound" ? key : u.path(percentEncoded: false)
      if let bytes = Reference.resource(path, in: page.url) {
        player = try? AVAudioPlayer(data: bytes)
        player?.play()
      }
    }
  }
}
