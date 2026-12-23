import XCTest

@testable import Folio

final class DictionaryTests: XCTestCase {
  private let archive = URL(filePath: "/tmp/sample.sqlite")

  func testLegacyPreferenceAndReconciliation() throws {
    let suite = UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("B", forKey: "dictionary")
    XCTAssertEqual(
      DictionaryOrder.load(defaults: defaults, custom: ["A", "B"]),
      ["B", "A", Reference.wordnet, Reference.system])
    defaults.set(["A", Reference.system, "A", "Missing", "B"], forKey: DictionaryOrder.key)
    XCTAssertEqual(
      DictionaryOrder.load(defaults: defaults, custom: ["C", "A", "B"]),
      ["A", Reference.system, "B", "C", Reference.wordnet])
  }

  func testAllMatchesFollowUserOrderRegardlessOfMatchType() {
    func hit(_ name: String, _ match: DictionaryLookup.Match) -> DictionaryLookup {
      DictionaryLookup(
        source: name, head: "turn", rows: ["Turn around."], archive: nil,
        match: match, focus: nil)
    }
    let entries = [hit("a", .related), hit("b", .example), hit("c", .phrase), hit("d", .entry)]
    let lookup: (String, String) -> DictionaryLookup? = { _, source in
      entries.first { $0.source == source }
    }
    let sources = ["a", "missing", "b", "a", "c", "d"]
    let results = DictionaryLookup.search(term: "turn", sources: sources, lookup: lookup)
    XCTAssertEqual(results.map(\.source), ["a", "b", "c", "d"])
    XCTAssertEqual(results.map(\.match), [.related, .example, .phrase, .entry])
    XCTAssertEqual(
      DictionaryLookup.search(term: "turn", sources: ["d", "a", "b", "c"], lookup: lookup)
        .map(\.source), ["d", "a", "b", "c"])
    XCTAssertTrue(
      DictionaryLookup.search(term: "turn", sources: ["missing"], lookup: lookup).isEmpty)
    XCTAssertNil(DictionaryLookup.resolve(term: "no match", source: "X", archive: nil) { _ in nil })
  }

  func testLaterHeadBeatsSeeAlsoAndExample() throws {
    let bodies = [
      "carry": """
      <div class="collins_en_cn"><div class="caption">carry the day →see: day</div></div>
      <div class="collins_en_cn"><ul><li>We carry the day.</li></ul></div>
      """,
      "day": """
      <div class="collins_en_cn"><div class="caption">unrelated</div></div>
      <div class="collins_en_cn"><div class="caption">She <b>carries the day</b> by winning.</div>
      <ul><li>sample</li></ul></div>
      """,
    ]
    let hit = try XCTUnwrap(
      DictionaryLookup.resolve(term: "carry the day", source: "X", archive: archive) { key in
        bodies[key].map { .init(head: key, rows: [$0]) }
      })
    XCTAssertEqual(hit.head, "day")
    XCTAssertEqual(hit.match, .phrase)
    XCTAssertTrue(hit.rows[0].contains("unrelated"))
    let focus = try XCTUnwrap(hit.focus?.first)
    XCTAssertTrue(focus.contains("sample"))
    XCTAssertFalse(focus.contains("unrelated"))
  }

  func testPronounsTemplatesAndWordBoundaries() throws {
    let locator = try XCTUnwrap(PhraseLocator("in her stead"))
    XCTAssertTrue(locator.matches("In someone’s stead"))
    XCTAssertFalse(locator.matches("in her steady hand"))
    let body = """
      <div class="sense"><div class="def"><b>in</b> someone&#39;s <b>stead</b></div></div>
      <div class="sense">Unrelated</div>
      """
    XCTAssertEqual(locator.html(body)?.score, 2)
    let result = DictionaryLookup.resolve(term: " In   her stead ", source: "TSV", archive: nil) {
      key in
      key == "in sb's stead" ? .init(head: key, rows: ["replacement"]) : nil
    }
    XCTAssertEqual(result?.match, .entry)
    XCTAssertTrue(try XCTUnwrap(PhraseLocator("relieve someone of")).matches("relieves you of"))
    XCTAssertFalse(try XCTUnwrap(PhraseLocator("bear witness to")).matches("bear witness today"))
  }

  func testExampleIsNotADefinition() throws {
    let key = try XCTUnwrap(PhraseLocator("in the shade"))
    let xml =
      "<div class='sense'><b>shade</b><ul><li>In the <span>shade</span> of the tree.</li></ul></div>"
    let result = try XCTUnwrap(key.html(xml))
    XCTAssertEqual(result.score, 1)
    XCTAssertTrue(result.rows[0].contains("data-folio-hit"))
    XCTAssertEqual(key.plain(["noun · shelter; \"in the shade\""], wordNet: true)?.score, 1)
    XCTAssertNil(key.plain(["noun · shelter\n≈ in the shade"], wordNet: true))
    XCTAssertNil(key.html("<div class='sense' title='in the shade'>unrelated</div>"))
    XCTAssertNil(key.html("<!ENTITY a 'test'><div class='sense'>in the shade</div>"))
  }

  func testMultipleMatchingSensesRetainTheirExamples() throws {
    let html = """
      <div class="sense"><b>bask in</b><p>first</p></div>
      <div class="sense"><b>bask in</b><p>second</p></div>
      <div class="sense"><b>other</b><p>third</p></div>
      """
    let result = try XCTUnwrap(PhraseLocator("bask in")?.html(html)?.rows.first)
    XCTAssertTrue(result.contains("first"))
    XCTAssertTrue(result.contains("second"))
    XCTAssertFalse(result.contains("third"))
  }
}
