import SwiftUI
import UniformTypeIdentifiers

extension Store {
  func addDictionary() {
    guard !indexing else { return }
    let p = NSOpenPanel()
    p.allowedContentTypes = ["tsv", "txt", "tab", "mdx", "mdd"].compactMap {
      UTType(filenameExtension: $0)
    }
    p.message = L(
      "选择 MDX 或 MDD，自动加载同目录的同名资源包。也支持 UTF-8 制表符词典。",
      "Choose an MDX, MDD or tab-separated UTF-8 dictionary. Matching resource files will be loaded automatically."
    )
    guard p.runModal() == .OK, let url = p.url else { return }
    importReference(url)
  }
  func importReference(_ url: URL) {
    guard !indexing else { return }
    indexing = true
    Task {
      defer { indexing = false }
      do {
        let (name, count) = try await Task.detached(priority: .userInitiated) {
          try Reference.importDictionary(url)
        }.value
        settings.addDictionary(name)
        error =
          L("已导入「", "Imported “") + name + L("」共 ", "” with ") + String(count)
          + L(" 条释义。可在设置中调整词典顺序。", " definitions. Change the order in Settings.")
      } catch { self.error = error.localizedDescription }
    }
  }
  func choose() {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.allowedContentTypes =
      ["csv", "tsv", "txt", "json", "md"].compactMap { UTType(filenameExtension: $0) } + [.folder]
    p.message = L(
      "选择词库文件，或包含 Markdown 篇章的文件夹", "Select a vocabulary file or a folder of Markdown chapters.")
    if p.runModal() == .OK, let u = p.url { load(u) }
  }
  func load(_ url: URL) {
    if ["mdx", "mdd"].contains(url.pathExtension.lowercased()) {
      importReference(url)
      return
    }
    guard !importingBook, panel == nil else { return }
    importingBook = true
    Task {
      defer { importingBook = false }
      do {
        let sheet = try await Task.detached(priority: .userInitiated) { try SheetData.parse(url) }
          .value
        guard !sheet.rows.isEmpty || sheet.backup?.isEmpty == false else {
          throw Problem(L("没有可导入的词条。", "No entries to import."))
        }
        guard panel == nil else {
          throw Problem(L("请关闭当前面板后重试。", "Close the current sheet and try again."))
        }
        panel = .load(sheet)
      } catch { self.error = error.localizedDescription }
    }
  }
  func export(backup: Bool) {
    let p = NSSavePanel()
    p.nameFieldStringValue =
      backup
      ? appDisplayName + L(" 备份.json", " Backup.json")
      : scope.title + ".csv"
    if p.runModal() == .OK, let u = p.url {
      do {
        if backup {
          try library.save(to: u)
        } else {
          let exported =
            scope == .notebook
            ? marked.map { Entry(book: "单词本", data: ["word": $0.word, "个人星级": String($0.stars)]) }
            : (studying ? filteredEntries() : visible)
          try SheetData.export(exported).write(to: u, atomically: true, encoding: .utf8)
        }
      } catch { self.error = error.localizedDescription }
    }
  }
  func new(_ word: String = "") {
    var e = Entry(book: scope.book ?? "我的生词", data: ["word": word])
    if case .group(_, let g) = scope { e[.group] = g }
    panel = .create(e)
  }
  @objc func collect(
    _ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
  ) {
    guard let s = board.string(forType: .string)?.clean, !s.isEmpty else { return }
    guard panel == nil else {
      error.pointee =
        L(
          "请先关闭 \(appDisplayName) 中打开的面板。", "Close the open panel in \(appDisplayName) first."
        ) as NSString
      return
    }
    NSApp.activate(ignoringOtherApps: true)
    NSApp.windows.first(where: { $0.canBecomeMain })?.makeKeyAndOrderFront(nil)
    panel = .create(Entry(book: "我的生词", data: ["word": s]))
  }
}
