import Foundation

/// Absolute paths stay in local preferences, never in a shared backup or CSV.
enum SourceLinks {
  static let key = "sourceFolders"
  static func remember(_ folder: URL, for book: String, defaults: UserDefaults = .standard) {
    var paths = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    paths[book] = folder.path
    defaults.set(paths, forKey: key)
  }
  static func resolve(_ path: String, book: String, defaults: UserDefaults = .standard) -> URL? {
    guard !path.isEmpty, !path.hasPrefix("/"), path.lowercased().hasSuffix(".md"),
      let folder = defaults.dictionary(forKey: key)?[book] as? String
    else { return nil }
    return resolve(path, folder: URL(fileURLWithPath: folder, isDirectory: true))
  }
  static func resolve(_ path: String, folder: URL) -> URL? {
    guard !path.isEmpty, !path.hasPrefix("/"), path.lowercased().hasSuffix(".md") else {
      return nil
    }
    let base = folder.resolvingSymlinksInPath()
    let root = base.deletingLastPathComponent().standardizedFileURL
    let file = base.appending(path: path).standardizedFileURL.resolvingSymlinksInPath()
    guard file.path.hasPrefix(root.path + "/"), file.pathExtension.lowercased() == "md",
      (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    else { return nil }
    return file
  }
}
