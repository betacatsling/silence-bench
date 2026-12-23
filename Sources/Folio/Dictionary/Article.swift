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
  let follow: (String) -> Void
  @ViewBuilder let heading: (ArticleHeading) -> Heading
  @LocalState private var height: CGFloat = 140
  @LocalState private var info = ArticleHeading()
  var body: some View {
    heading(info)
    ArticleWeb(url: url, html: bodyHTML, term: term, follow: follow, height: $height, info: $info)
      .frame(maxWidth: .infinity).frame(height: height)
  }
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
  let url: URL
  let html: String
  let term: String
  let follow: (String) -> Void
  @Binding var height: CGFloat
  @Binding var info: ArticleHeading
  func makeCoordinator() -> Bridge { Bridge(parent: self) }
  func makeNSView(context: Context) -> WKWebView {
    let c = WKWebViewConfiguration()
    c.websiteDataStore = .nonPersistent()
    c.defaultWebpagePreferences.allowsContentJavaScript = false
    c.mediaTypesRequiringUserActionForPlayback = .all
    c.setURLSchemeHandler(context.coordinator, forURLScheme: "folioasset")
    let controller = c.userContentController
    controller.add(context.coordinator, contentWorld: .defaultClient, name: "measure")
    // Only our own code runs, in WebKit's isolated client world. Imported scripts stay disabled.
    let key =
      (try? JSONEncoder().encode(term)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    let measure = """
      \(Self.reader)
      let heading = {};
      try { heading = styleArticle(\(key), \(interfaceLanguage == "en")); }
      catch (error) { console.warn("Dictionary layout", error); }
      let previousHeight = 0;
      const measure = () => {
        const body = document.body;
        const height = Math.ceil(Math.max(body.getBoundingClientRect().height, body.scrollHeight));
        if (height > 0 && height !== previousHeight) {
          previousHeight = height;
          window.webkit.messageHandlers.measure.postMessage({height, ...heading});
        }
      };
      new ResizeObserver(measure).observe(document.body);
      window.addEventListener('load', measure);
      measure();
      """
    controller.addUserScript(
      WKUserScript(
        source: measure, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
    let web = InlineArticleView(frame: .zero, configuration: c)
    web.setValue(false, forKey: "drawsBackground")
    web.navigationDelegate = context.coordinator
    return web
  }
  static func dismantleNSView(_ v: WKWebView, coordinator: Bridge) {
    v.stopLoading()
    v.configuration.userContentController.removeScriptMessageHandler(
      forName: "measure", contentWorld: .defaultClient)
    coordinator.player?.stop()
  }
  private static let styles =
    Bundle.main.url(forResource: "Article", withExtension: "css")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
  private static let reader =
    Bundle.main.url(forResource: "Article", withExtension: "js")
    .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

  func updateNSView(_ view: WKWebView, context: Context) {
    context.coordinator.parent = self
    if context.coordinator.last == html { return }
    context.coordinator.last = html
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
    view.loadHTMLString(page, baseURL: URL(string: "folioasset://local/"))
  }
  final class Bridge: NSObject, WKURLSchemeHandler, WKScriptMessageHandler, WKNavigationDelegate {
    var parent: ArticleWeb
    var last: String?
    var player: AVAudioPlayer?
    init(parent: ArticleWeb) { self.parent = parent }
    func userContentController(
      _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) {
      guard message.frameInfo.isMainFrame, let data = message.body as? [String: Any],
        let h = data["height"] as? Double,
        h.isFinite, h > 0
      else { return }
      let info = ArticleHeading(
        pronunciation: data["pronunciation"] as? String ?? "",
        partOfSpeech: data["partOfSpeech"] as? String ?? "")
      if parent.info != info { parent.info = info }
      let height = CGFloat(min(120000, ceil(h) + 6))
      if parent.height != height { parent.height = height }
    }
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
      guard let u = task.request.url, u.host == "local",
        let data = Reference.resource(u.path(percentEncoded: false), in: parent.url)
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
      guard action.navigationType == .linkActivated else { return }
      let key =
        String(u.absoluteString.dropFirst((u.scheme?.count ?? 0) + 1)).trimmingCharacters(
          in: CharacterSet(charactersIn: "/")
        ).removingPercentEncoding ?? ""
      if u.scheme == "entry" {
        parent.follow(key.components(separatedBy: "#")[0].replacingOccurrences(of: "_", with: " "))
      } else if u.scheme == "sound"
        || (u.scheme == "folioasset"
          && ["wav", "mp3", "m4a", "aac"].contains(u.pathExtension.lowercased()))
      {
        let path = u.scheme == "sound" ? key : u.path(percentEncoded: false)
        if let bytes = Reference.resource(path, in: parent.url) {
          player = try? AVAudioPlayer(data: bytes)
          player?.play()
        }
      }
    }
  }
}
