import Foundation

/// Keep optional local voices outside the bundle before Sparkle replaces it.
struct VoicePack {
  let root: URL
  var helper: URL { root.appending(path: "MacOS/Pronounce") }
  var voices: URL { root.appending(path: "Resources/Voices") }

  private static let bundled = VoicePack(root: Bundle.main.bundleURL.appending(path: "Contents"))
  private static let saved = VoicePack(root: Library.folder.appending(path: "VoicePack"))
  private static let libraries = ["libonnxruntime.1.23.2.dylib", "libsherpa-onnx-c-api.dylib"]

  var complete: Bool {
    let files = FileManager.default
    return files.isExecutableFile(atPath: helper.path)
      && ["US", "GB"].allSatisfy {
        files.fileExists(atPath: voices.appending(path: "\($0)/model.onnx").path)
      }
      && Self.libraries.allSatisfy {
        files.fileExists(atPath: root.appending(path: "Frameworks/\($0)").path)
      }
  }
  static var current: VoicePack? {
    if bundled.complete { return bundled }
    return saved.complete ? saved : nil
  }
  static func preserve() throws {
    if bundled.complete { try bundled.copy(to: saved.root) }
  }
  func copy(to destination: URL) throws {
    let files = FileManager.default
    let stage = VoicePack(
      root: destination.deletingLastPathComponent().appending(path: UUID().uuidString))
    defer { try? files.removeItem(at: stage.root) }
    for folder in ["Resources", "MacOS", "Frameworks"] {
      try files.createDirectory(
        at: stage.root.appending(path: folder), withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    try files.copyItem(at: helper, to: stage.helper)
    try files.copyItem(at: voices, to: stage.voices)
    for lib in Self.libraries {
      let path = "Frameworks/\(lib)"
      try files.copyItem(at: root.appending(path: path), to: stage.root.appending(path: path))
    }
    guard stage.complete else { throw CocoaError(.fileReadCorruptFile) }
    if files.fileExists(atPath: destination.path) {
      _ = try files.replaceItemAt(destination, withItemAt: stage.root)
    } else {
      try files.moveItem(at: stage.root, to: destination)
    }
  }
}
