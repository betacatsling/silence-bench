import Foundation

/// A short query is matched against sense boundaries, never against the raw HTML of an article.
struct PhraseLocator {
  private static let possessives: Set<String> = [
    "my", "your", "his", "her", "its", "our", "their", "one's", "someone's", "somebody's", "sb's",
  ]
  private static let people: Set<String> = ["someone", "somebody", "sb"]
  private static let objects: Set<String> = ["me", "you", "him", "her", "us", "them"]
  private static let reflexives: Set<String> = [
    "myself", "yourself", "oneself", "herself", "himself", "itself", "ourselves", "themselves",
    "yourselves",
  ]
  private let tokens: [String]
  private let requiredWord: String?

  init?(_ term: String) {
    tokens = Self.words(term)
    guard (2...24).contains(tokens.count) else { return nil }
    // Only the first word inflects. A non-pronoun later in the phrase must
    // occur literally even when a dictionary uses a different pronoun.
    requiredWord = tokens.dropFirst().filter {
      !Self.possessives.contains($0) && !Self.people.contains($0)
        && !Self.objects.contains($0) && !Self.reflexives.contains($0)
    }.max { $0.utf8.count < $1.utf8.count }
  }

  /// Dictionaries sometimes index a pattern rather than a particular pronoun.
  var templates: [String] {
    var substitutions: [(Set<String>, [String])] = []
    if tokens.contains(where: Self.possessives.contains) {
      substitutions.append((Self.possessives, ["someone's", "one's", "somebody's", "sb's"]))
    }
    if tokens.contains(where: Self.people.contains) {
      substitutions.append((Self.people, ["someone", "somebody", "sb"]))
    }
    if tokens.contains(where: Self.reflexives.contains) {
      substitutions.append((Self.reflexives, ["oneself", "yourself"]))
    }
    return substitutions.flatMap { group, variants in
      variants.map { variant in
        tokens.map { group.contains($0) ? variant : $0 }.joined(separator: " ")
      }
    }.filter { $0 != tokens.joined(separator: " ") }
  }

  private static func words(_ s: String) -> [String] {
    s.normal.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "-" }.map(String.init)
  }

  private func equivalent(_ lhs: String, _ rhs: String, first: Bool) -> Bool {
    if lhs == rhs { return true }
    if Self.possessives.contains(lhs) && Self.possessives.contains(rhs) { return true }
    if Self.reflexives.contains(lhs) && Self.reflexives.contains(rhs) { return true }
    if Self.people.contains(lhs) && (Self.people.contains(rhs) || Self.objects.contains(rhs)) {
      return true
    }
    if Self.objects.contains(lhs) && Self.people.contains(rhs) { return true }
    guard first, min(lhs.count, rhs.count) >= 3 else { return false }
    let (stem, form) = lhs.count < rhs.count ? (lhs, rhs) : (rhs, lhs)
    if form == stem + "s" || form == stem + "ed" || form == stem + "ing" { return true }
    if stem.hasSuffix("e") && (form == stem + "d" || form == stem.dropLast() + "ing") {
      return true
    }
    if stem.hasSuffix("y") && (form == stem.dropLast() + "ies" || form == stem.dropLast() + "ied") {
      return true
    }
    return ["sh", "ch", "s", "x", "o"].contains(where: stem.hasSuffix) && form == stem + "es"
  }

  func matches(_ value: String) -> Bool {
    let words = Self.words(value)
    guard words.count >= tokens.count else { return false }
    return (0...(words.count - tokens.count)).contains { start in
      tokens.indices.allSatisfy { equivalent(tokens[$0], words[start + $0], first: $0 == 0) }
    }
  }

  struct Focus: Sendable {
    let score: Int
    let rows: [String]
  }

  func plain(_ lines: [String], wordNet: Bool = false) -> Focus? {
    var definitions = [String]()
    var examples = [String]()
    for line in lines {
      // WordNet stores examples in quotes and synonyms on a separate line.
      let text = wordNet ? String(line.prefix { $0 != "\n" }) : line
      let parts = wordNet ? text.components(separatedBy: "; \"") : [text]
      if !text.hasPrefix("▸"), matches(parts[0]) {
        definitions.append(line)
      } else if text.hasPrefix("▸") && matches(text) || parts.dropFirst().contains(where: matches) {
        examples.append(line)
      }
    }
    if !definitions.isEmpty { return Focus(score: 2, rows: definitions) }
    return examples.isEmpty ? nil : Focus(score: 1, rows: examples)
  }

  private static let blocks: Set<String> = [
    "collins_en_cn", "sense", "sense-block", "def-block", "idm-g", "phrv-g", "sn-g",
    "idiom-block", "phrasal-verb-block", "Sense", "definition", "phrase-block",
  ]
  private static let labels: Set<String> = [
    "caption", "def", "definition", "idm", "phrv", "phrase", "idiom", "headword", "hw", "DEF",
  ]
  private static let examples: Set<String> = [
    "example", "examples", "examp", "x", "eg", "ex", "EXAMPLE",
  ]

  private func strength(of node: XMLElement) -> Int {
    if let requiredWord, let text = node.stringValue, !text.normal.contains(requiredWord) {
      return 0
    }
    var best = 0
    func visit(_ element: XMLElement, example: Bool) {
      guard best < 3, let tag = element.name, !["script", "style", "link"].contains(tag) else {
        return
      }
      let classes = element.classNames
      let isExample = example || tag == "ul" || !classes.isDisjoint(with: Self.examples)
      let title = ["b", "strong", "dt", "h3", "h4"].contains(tag)
      let label = !classes.isDisjoint(with: Self.labels)
      if label && (element.stringValue ?? "").contains("→see:") { return }
      if title || label || ["p", "li", "dd"].contains(tag) {
        let text = element.stringValue ?? ""
        if matches(text) && !text.contains("→see:") {
          best = max(best, isExample ? 1 : title ? 3 : 2)
        }
      }
      for case let child as XMLElement in element.children ?? [] {
        visit(child, example: isExample)
      }
    }
    visit(node, example: false)
    if best == 0, let value = node.stringValue, !value.contains("→see:"), matches(value) {
      best = 1
    }
    return best
  }

  func html(_ html: String) -> Focus? {
    guard html.utf8.count < 2_000_000, !html.localizedCaseInsensitiveContains("<!ENTITY"),
      let document = try? XMLDocument(
        data: Data(html.utf8),
        options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
      let classes = try? document.nodes(forXPath: "//@class")
    else { return nil }
    var blocks = classes.compactMap { attribute -> XMLElement? in
      guard let value = attribute.stringValue,
        value.split(whereSeparator: \.isWhitespace).contains(where: {
          Self.blocks.contains(String($0))
        })
      else { return nil }
      return attribute.parent as? XMLElement
    }
    if blocks.isEmpty {
      // Plain dictionary exports often use a paragraph or a list item per definition.
      blocks =
        (try? document.nodes(forXPath: "//p[.//b or .//strong] | //li[.//b or .//strong]")
          as? [XMLElement]) ?? []
    }
    var best = 0
    var selected: [XMLElement] = []
    for node in blocks {
      if Task.isCancelled { return nil }
      let score = strength(of: node)
      guard score > 0, score >= best else { continue }
      if score > best {
        selected.removeAll()
        best = score
      }
      selected.append(node)
    }
    guard best > 0 else { return nil }
    // If both an outer sense group and an inner sense match, keep only the smaller unit.
    let ids = Set(selected.map(ObjectIdentifier.init))
    var ancestors = Set<ObjectIdentifier>()
    for node in selected {
      var parent = node.parent
      while let element = parent {
        if ids.contains(ObjectIdentifier(element)) { ancestors.insert(ObjectIdentifier(element)) }
        parent = element.parent
      }
    }
    let senses = selected.filter { !ancestors.contains(ObjectIdentifier($0)) }
    if best == 1 {
      for sense in senses {
        for case let line as XMLElement in (try? sense.nodes(forXPath: ".//li")) ?? []
        where matches(line.stringValue ?? "") {
          if let flag = XMLNode.attribute(withName: "data-folio-hit", stringValue: "true")
            as? XMLNode
          {
            line.addAttribute(flag)
          }
        }
      }
    }
    let links = (try? document.nodes(forXPath: "//link[@rel='stylesheet']")) ?? []
    let fragment = (links + senses).map { $0.xmlString(options: .nodeExpandEmptyElement) }.joined()
    return Focus(score: best, rows: [fragment])
  }
}

extension XMLElement {
  fileprivate var classNames: Set<String> {
    let value = attribute(forName: "class")?.stringValue ?? ""
    return Set(value.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
