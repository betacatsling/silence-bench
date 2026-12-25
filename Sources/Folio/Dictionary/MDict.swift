import Foundation
import SQLite3

extension Reference {
  static func importDictionary(
    _ url: URL, into directory: URL = folder,
    helper: URL? = Bundle.main.url(
      forResource: "import_mdict", withExtension: "py", subdirectory: "MDict")
  ) throws -> (String, Int) {
    guard ["mdx", "mdd"].contains(url.pathExtension.lowercased()) else {
      return try importTSV(url, into: directory)
    }
    guard let helper else { throw Problem("找不到 MDict 导入组件。") }
    var name = url.deletingPathExtension().lastPathComponent.clean
    if url.pathExtension.lowercased() == "mdd"
      && !FileManager.default.fileExists(
        atPath: url.deletingPathExtension().appendingPathExtension("mdx").path)
    {
      name = name.replacingOccurrences(of: "\\.\\d+$", with: "", options: .regularExpression)
    }
    guard !name.isEmpty, !name.hasPrefix("."), ![system, wordnet, "ECDICT"].contains(name) else {
      throw Problem("请更换词典文件名。")
    }
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    let stage = directory.appending(path: "." + UUID().uuidString + ".tmp")
    let dest = directory.appending(path: name + ".sqlite")
    guard !fm.fileExists(atPath: dest.path) else { throw Problem("已有同名词典。请把 MDX 和 MDD 一起改名后再导入。") }
    defer {
      try? fm.removeItem(at: stage)
      try? fm.removeItem(atPath: stage.path + "-journal")
    }
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    task.arguments = ["-I", "-B", helper.path, url.path, stage.path]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    let response = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    guard task.terminationStatus == 0, let count = response?["entries"] as? Int, count > 0 else {
      throw Problem(response?["error"] as? String ?? "MDict 导入失败，请检查词典文件和本机命令行工具。")
    }
    try fm.moveItem(at: stage, to: dest)
    return (name, count)
  }
  static func isMDict(_ url: URL) -> Bool {
    DictionaryReader(url)?.isMDict == true
  }
  static func resource(_ path: String, in url: URL) -> Data? {
    let key = path.normal.replacingOccurrences(of: "\\", with: "/").trimmingCharacters(
      in: CharacterSet(charactersIn: "/"))
    return DictionaryReader(url)?.blob("SELECT content FROM resources WHERE path=?", key: key)
  }
  static func article(_ word: String, in url: URL) -> (head: String, html: String)? {
    DictionaryReader(url)?.article(word)
  }
}

extension Reference.DictionaryReader {
  var isMDict: Bool {
    blob("SELECT value FROM mdict_info WHERE name=?", key: "source") != nil
  }

  func article(_ word: String) -> (head: String, html: String)? {
    var term = word.normal
    var seen = Set<String>()
    for _ in 0..<12 {
      guard seen.insert(term).inserted else { return nil }
      let results = lookup(term)
      guard let body = results.first else {
        guard let d = blob("SELECT head FROM related WHERE term=? LIMIT 1", key: term),
          let next = String(data: d, encoding: .utf8)
        else { return nil }
        term = next
        continue
      }
      if body.clean.hasPrefix("@@@LINK=") {
        term = String(body.clean.dropFirst(8)).normal
        continue
      }
      return (term, results.joined(separator: "<hr>"))
    }
    return nil
  }
}
