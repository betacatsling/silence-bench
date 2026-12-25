import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Keep a single bounded, orientation-corrected copy. Never retain the source
/// path, security scope or the original camera metadata in preferences.
struct BackgroundImage: Sendable {
  let url: URL

  init(folder: URL) {
    url = folder.appending(path: "Themes/Custom.png")
  }

  func load() -> NSImage? {
    guard let image = NSImage(contentsOf: url), image.isValid else { return nil }
    return image
  }

  func replace(from source: URL) async throws -> NSImage {
    let image = try await Task.detached(priority: .userInitiated) {
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 2560,
      ]
      let data = NSMutableData()
      guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
        let thumbnail = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary),
        let output = CGImageDestinationCreateWithData(
          data, UTType.png.identifier as CFString, 1, nil)
      else { throw CocoaError(.fileReadCorruptFile) }
      CGImageDestinationAddImage(output, thumbnail, nil)
      guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url, options: .atomic)
      return thumbnail
    }.value
    return NSImage(cgImage: image, size: .zero)
  }

  func remove() throws {
    do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
  }
}
