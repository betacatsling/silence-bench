import WebKit
import XCTest

final class ArticleTests: XCTestCase {
  // Exercise real HTML parsing, disclosure controls and CSS without any installed dictionaries.
  @MainActor
  func testBilingualReading() async throws {
    let reader = try String(contentsOfFile: "Resources/Article.js", encoding: .utf8)
    let styles = try String(contentsOfFile: "Resources/Article.css", encoding: .utf8)
    let html = """
      <div class="ODECN">
        <div class="headword"><h2>page</h2><span class="pron">/peɪdʒ/</span></div>
        <div class="main"><div class="content"><div class="cont-list">
          <div class="pos">noun</div>
          <div class="item"><strong class="snum">1</strong><div class="defs">
            <dl><dt><div class="odef">a sheet</div><div class="def">纸页：</div></dt>
              <dd><div class="example"><p class="en">Page <em>one</em>, pages.</p></div></dd></dl>
            <div class="sub_defs"><dl><dt><div class="def">（书报、杂志的）读者（群）</div></dt></dl></div>
            <div class="sub_defs"><dl><dt><a href="entry://leaf">leaf</a></dt></dl></div>
          </div></div>
          <strong class="snum">2</strong><div class="defs"><dl><dt>仆人</dt></dl></div>
          <div class="sub_defs ssingle"><dl><dt>侍从</dt></dl></div>
        </div></div></div>
      </div>
      """
    let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 500, height: 120))
    let script = """
      \(reader)
      document.head.innerHTML = '<style>' + css + '</style>';
      document.body.innerHTML = html;
      const info = styleArticle("page", false);
      const groups = document.querySelectorAll("details");
      const link = document.querySelector("a");
      const before = document.body.offsetHeight;
      const closed = link.offsetHeight === 0;
      groups[0].querySelector("summary").click();
      return {
        ...info, merged: document.querySelector("h2").offsetHeight === 0,
        gloss: document.querySelector("dt").firstElementChild.textContent,
        example: document.querySelector(".example").textContent,
        emphasis: document.querySelector("em").textContent,
        highlights: Array.from(document.querySelectorAll(".folio-keyword"), n => n.textContent),
        counts: Array.from(groups, group => group.querySelectorAll(".sub_defs").length),
        hint: groups[0].querySelector("summary span").textContent,
        independent: groups[0].open && !groups[1].open,
        revealed: closed && link.offsetHeight > 0 && document.body.offsetHeight > before,
        href: link.getAttribute("href")
      };
      """
    let result = try await view.callAsyncJavaScript(
      script, arguments: ["css": styles, "html": html], in: nil, contentWorld: .defaultClient)
    let data = try XCTUnwrap(result as? [String: Any])
    XCTAssertEqual(data["pronunciation"] as? String, "/peɪdʒ/")
    XCTAssertEqual(data["partOfSpeech"] as? String, "noun")
    XCTAssertEqual(data["merged"] as? Bool, true)
    XCTAssertEqual(data["gloss"] as? String, "纸页")
    XCTAssertEqual(data["example"] as? String, "Page one, pages.")
    XCTAssertEqual(data["emphasis"] as? String, "one")
    XCTAssertEqual(data["highlights"] as? [String], ["Page"])
    XCTAssertEqual(data["counts"] as? [Int], [2, 1])
    XCTAssertEqual(data["hint"] as? String, "读者群")
    XCTAssertEqual(data["independent"] as? Bool, true)
    XCTAssertEqual(data["revealed"] as? Bool, true)
    XCTAssertEqual(data["href"] as? String, "entry://leaf")
  }

  @MainActor
  func testAmbiguousHeadingsAndUnknownDictionariesStayIntact() async throws {
    let reader = try String(contentsOfFile: "Resources/Article.js", encoding: .utf8)
    let view = WKWebView(frame: .zero)
    let result = try await view.callAsyncJavaScript(
      """
      \(reader)
      document.body.innerHTML = '<div class="ODECN"><div class="headword"><h2>bat<sup>2</sup></h2>' +
        '<span class="pron">/bæt/</span></div></div><div class="example">bat</div>';
      const before = document.body.innerHTML;
      const info = styleArticle("bat", true);
      return !Object.keys(info).length && before === document.body.innerHTML;
      """, arguments: [:], in: nil, contentWorld: .defaultClient)
    XCTAssertEqual(result as? Bool, true)
  }
}
