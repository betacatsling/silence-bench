import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ReadingImport {
  /// Only read local images inside the chosen collection. Store a downsampled copy,
  /// never an absolute path, a remote resource or an executable HTML document.
  private static func picture(_ path: String, file: URL, root: URL) -> Data? {
    guard !path.hasPrefix("/"), !path.contains(":") else { return nil }
    let target = file.deletingLastPathComponent().appending(path: path)
      .standardizedFileURL.resolvingSymlinksInPath()
    guard target.path.hasPrefix(root.standardizedFileURL.resolvingSymlinksInPath().path + "/"),
      ["png", "jpg", "jpeg", "webp", "gif"].contains(target.pathExtension.lowercased()),
      (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
      let source = CGImageSourceCreateWithURL(target as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 420,
        ] as CFDictionary)
    else { return nil }
    let buffer = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(buffer, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? buffer as Data : nil
  }

  static func parse(
    file: URL, book: String, path: String = "", source: String = "",
    imageRoot: URL? = nil
  ) throws -> ReadingArticle {
    let raw = try String(contentsOf: file, encoding: .utf8)
    let markdown = ["md", "markdown"].contains(file.pathExtension.lowercased())
    let lines = raw.split(whereSeparator: \.isNewline).map { String($0).clean }
    let heading = markdown ? lines.first(where: { $0.hasPrefix("# ") }) : nil
    let title =
      heading.map { String($0.dropFirst(2)).clean }
      ?? file.deletingPathExtension().lastPathComponent
    var text = ""
    var styles: [ReadingArticle.Style] = []
    var position = 0
    func emit(_ line: String, _ kind: ReadingArticle.Style.Kind? = nil, image: Data? = nil) {
      if !text.isEmpty {
        text.append("\n")
        position += 1
      }
      if let kind {
        styles.append(
          .init(
            range: NSRange(location: position, length: line.utf16.count), kind: kind, image: image))
      }
      text += line
      position += line.utf16.count
    }
    let imagePattern = try NSRegularExpression(
      pattern: #"<img\s+[^>]*?src="([^"]+)"[^>]*>|!\[[^\]]*\]\(([^)]+)\)"#)
    let emphasis = try NSRegularExpression(pattern: #"\*\*([^*]+)\*\*"#)
    emit(title, .title)
    var skippedTitle = false
    var hasBody = false
    for item in lines where !item.isEmpty {
      guard markdown else {
        emit(item)
        hasBody = true
        continue
      }
      if !skippedTitle, item == heading {
        skippedTitle = true
        continue
      }
      if item.hasPrefix("["), item.contains("](README.md)") || item.contains("[总目录](") { continue }
      if item == "---" {
        emit("⁕", .divider)
        continue
      }
      if item.hasPrefix("#"), let space = item.firstIndex(of: " "),
        item[..<space].allSatisfy({ $0 == "#" })
      {
        let name = String(item[item.index(after: space)...]).clean
        if !name.isEmpty { emit(name, .heading) }
        continue
      }
      var line = item
      if line.contains("<img") || line.contains("![") {
        let original = line as NSString
        let range = NSRange(location: 0, length: original.length)
        for match in imagePattern.matches(in: line, range: range) {
          let key = match.range(at: 1).location == NSNotFound ? 2 : 1
          let relative = original.substring(with: match.range(at: key))
          if let data = picture(
            relative, file: file, root: imageRoot ?? file.deletingLastPathComponent())
          {
            emit("\u{fffc}", .image, image: data)
          }
        }
        line = imagePattern.stringByReplacingMatches(in: line, range: range, withTemplate: "").clean
        if line.isEmpty { continue }
      }
      hasBody = true
      if line.hasPrefix("*"), line.hasSuffix("*"), !line.hasPrefix("**"), line.count > 2 {
        emit(String(line.dropFirst().dropLast()), .aside)
        continue
      }
      if line.hasPrefix("> ") { line = String(line.dropFirst(2)) }
      if line.contains("**") {
        let range = NSRange(location: 0, length: line.utf16.count)
        for (i, m) in emphasis.matches(in: line, range: range).enumerated() {
          var span = m.range(at: 1)
          span.location += position + 1 - 2 - 4 * i
          styles.append(.init(range: span, kind: .speaker))
        }
        line = emphasis.stringByReplacingMatches(in: line, range: range, withTemplate: "$1")
      }
      emit(line)
    }
    guard hasBody, !title.clean.isEmpty else {
      throw Problem("Empty article: \(file.lastPathComponent)")
    }
    return ReadingArticle(
      book: book, title: title, source: source.isEmpty ? title : source,
      path: path, text: text, styles: styles)
  }

  static func linked(book: String, entries: [Entry], folder: URL, excluding: Set<String>) throws
    -> [ReadingArticle]
  {
    let groups = Dictionary(
      grouping: entries.filter {
        $0.book == book && !$0[Entry.sourcePathKey].isEmpty
          && !excluding.contains($0[Entry.sourcePathKey])
      }, by: { $0[Entry.sourcePathKey] })
    var result = [ReadingArticle]()
    var seen = Set<String>()
    for entry in entries where entry.book == book {
      let path = entry[Entry.sourcePathKey]
      guard let rows = groups[path], seen.insert(path).inserted else { continue }
      guard let file = SourceLinks.resolve(path, folder: folder) else {
        throw Problem("Missing source: \(path)")
      }
      var article = try parse(
        file: file, book: book, path: path, source: entry[.source],
        imageRoot: folder.resolvingSymlinksInPath().deletingLastPathComponent())
      article.connect(rows)
      result.append(article)
    }
    return result
  }
}
