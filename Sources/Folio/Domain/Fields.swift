import Foundation

/// Stable storage keys and default column order for headerless spreadsheets.
enum EntryField: String, CaseIterable, Identifiable {
  case word, meaning, example, translation, scene, note, group, ipa, pos, definition, source, tags,
    star

  var id: Self { self }
  static let keys = allCases.map(\.rawValue)

  var labels: (chinese: String, english: String) {
    switch self {
    case .word: ("单词", "Word")
    case .meaning: ("释义", "Meaning")
    case .example: ("例句", "Example")
    case .translation: ("例句译文", "Translation")
    case .scene: ("场景", "Scene")
    case .note: ("笔记", "Note")
    case .group: ("分组", "Chapter")
    case .ipa: ("音标", "Phonetics")
    case .pos: ("词性", "Part of speech")
    case .definition: ("英文释义", "English definition")
    case .source: ("出处", "Source")
    case .tags: ("标签", "Tags")
    case .star: ("加入单词本", "Add to Notebook")
    }
  }

  private var aliases: [String] {
    switch self {
    case .word: ["term", "front", "expression", "单词或短语", "词条", "词汇", "英文", "短语"]
    case .meaning: ["cn", "back", "中文", "中文释义", "释义中文", "解释", "释意", "翻译", "释义（中文）"]
    case .example: ["sentence", "quote", "q", "原句", "例句原文"]
    case .translation: ["例句翻译", "译文", "t"]
    case .scene: ["context", "情景", "语境", "场景描述"]
    case .note: ["备注", "notes", "n"]
    case .group: ["chapter", "章节", "ch"]
    case .ipa: ["phonetic"]
    case .pos: []
    case .definition: ["en", "英英释义"]
    case .source: ["来源"]
    case .tags: ["tag"]
    case .star: ["starred", "星标", "bookmark"]
    }
  }

  private static let headers = allCases.reduce(into: [String: Self]()) { result, field in
    for header in [field.rawValue, field.labels.chinese] + field.aliases {
      result[header] = field
    }
  }

  static func matching(_ header: String) -> Self? { headers[header.normal] }
}

extension Dictionary where Key == String, Value == String {
  subscript(_ field: EntryField) -> String? {
    get { self[field.rawValue] }
    set { self[field.rawValue] = newValue }
  }
}
