import Foundation

let fields = [
  "word", "meaning", "example", "translation", "scene", "note", "group", "ipa", "pos", "definition",
  "source", "tags", "star",
]
let labels = ["单词", "释义", "例句", "例句译文", "场景", "笔记", "分组", "音标", "词性", "英文释义", "出处", "标签", "星标"]
let aliases = ["term", "front", "expression", "单词或短语", "词条", "词汇", "英文", "短语"].reduce(into: [
  "cn": "meaning", "back": "meaning", "中文": "meaning", "中文释义": "meaning", "释义中文": "meaning",
  "解释": "meaning", "释意": "meaning", "翻译": "meaning", "释义（中文）": "meaning",
  "sentence": "example", "quote": "example", "q": "example", "原句": "example", "例句原文": "example",
  "例句翻译": "translation", "译文": "translation", "t": "translation", "context": "scene", "情景": "scene",
  "语境": "scene", "场景描述": "scene", "备注": "note", "notes": "note", "n": "note", "chapter": "group",
  "章节": "group", "ch": "group", "phonetic": "ipa", "en": "definition", "英英释义": "definition",
  "来源": "source", "tag": "tags", "starred": "star",
]) { $0[$1] = "word" }
