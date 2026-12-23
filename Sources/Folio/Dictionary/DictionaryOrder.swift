import Foundation

struct DictionaryOrder {
  static let key = "dictionaryOrder"
  static func load(defaults: UserDefaults = .standard, custom: [String] = Reference.custom)
    -> [String]
  {
    let available = custom + [Reference.wordnet, Reference.system]
    let saved =
      defaults.stringArray(forKey: key) ?? [
        defaults.string(forKey: "dictionary") ?? Reference.system
      ]
    var seen = Set<String>()
    return (saved + available).filter { available.contains($0) && seen.insert($0).inserted }
  }
}
