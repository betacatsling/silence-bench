import SwiftUI

struct ImportView: View {
  @EnvironmentObject var s: Store
  @LocalState var data: SheetData
  @LocalState var update = false
  @LocalState var fill = false
  @LocalState var message = ""
  @LocalState var preview = [Entry]()
  @LocalState var invalid = ""
  @LocalState var duplicate = 0
  func rebuild() {
    do {
      preview = try data.build()
      let old = Set(s.library.entries.map(\.key))
      duplicate = preview.filter { old.contains($0.key) }.count
      invalid =
        preview.isEmpty && data.backup?.notebook?.isEmpty != false
          && data.backup?.reading.isEmpty != false
        ? L("没有找到单词。", "No words found.") : ""
    } catch {
      invalid = error.localizedDescription
      preview = []
    }
  }
  func save() {
    do {
      var lib = s.library
      if let backup = data.backup {
        if !lib.entries.isEmpty || lib.notebook?.isEmpty == false || !lib.reading.isEmpty {
          try lib.save(to: s.folder.appending(path: "BeforeRestore-\(UUID()).json"))
        }
        lib = backup
      } else {
        lib.merge(fill ? preview.map(Lexicon.fill) : preview, update: update)
      }
      try s.commit(lib)
      if let folder = data.sourceFolder {
        SourceLinks.remember(folder, for: data.name.clean)
      }
      s.panel = nil
      if data.backup == nil {
        s.openBook(data.name.clean)
      } else if let b = s.books.first {
        s.openBook(b)
      } else {
        s.browse()
      }
    } catch { message = error.localizedDescription }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(data.backup == nil ? L("导入词书", "Import book") : L("恢复备份", "Restore backup")).font(
          .title2.bold())
        Spacer()
        Text(L("\(data.rows.count) 行", "\(data.rows.count) rows")).foregroundStyle(.secondary)
      }
      if data.backup == nil {
        HStack {
          TextField(L("词书名称", "Book name"), text: $data.name)
          if data.raw != nil {
            Toggle(
              L("首行为列名", "Header row"),
              isOn: Binding(
                get: { data.firstIsHeader },
                set: {
                  data.configure($0)
                  rebuild()
                }))
          }
        }
        Text(
          L(
            "指定每列的用途。保留原列的内容会显示在词条下方。",
            "Choose a field for each column. Extra columns appear below each entry.")
        ).foregroundStyle(.secondary)
        ScrollView {
          Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
            GridRow {
              Text(L("原始列", "Column"))
              Text(L("导入为", "Map to"))
              Text(L("首行预览", "First row"))
            }.foregroundStyle(.secondary)
            ForEach(data.headers.indices, id: \.self) { i in
              GridRow {
                Text(data.headers[i]).frame(width: 105, alignment: .leading).lineLimit(1)
                Picker("", selection: $data.mapping[i]) {
                  Text(L("保留原列", "Keep column")).tag("+")
                  Text(L("忽略", "Ignore")).tag("")
                  Divider()
                  ForEach(fields.indices, id: \.self) { j in Text(fieldTitle(j)).tag(fields[j]) }
                }.labelsHidden().frame(width: 122)
                let row = data.rows.first ?? []
                Text(i < row.count ? row[i] : "—").lineLimit(1).frame(
                  maxWidth: .infinity, alignment: .leading
                ).help(i < row.count ? row[i] : "")
              }
            }
          }.padding(12)
        }.background(.background, in: .rect(cornerRadius: 10))
        Toggle(
          L("用离线词典补全空缺的音标和释义", "Fill in missing pronunciation and definitions offline"), isOn: $fill
        )
        Toggle(
          L("更新同词书、同分组、同场景的已有单词，保留进度", "Update matching entries and keep progress"), isOn: $update)
        if invalid.isEmpty {
          Text(
            L(
              "有效 \(preview.count) 条 · 与现有词条匹配 \(duplicate) 条 · 空词跳过 \(data.rows.count-preview.count) 行",
              "\(preview.count) valid · \(duplicate) matched · \(data.rows.count-preview.count) skipped"
            )
          ).foregroundStyle(.secondary)
        }
      } else {
        Text(
          L(
            "将用备份中的 \(data.rows.count) 条记录和 \(data.backup?.reading.count ?? 0) 篇文章替换所有词书、文章、单词本和学习进度。当前数据会先自动保存一份副本。",
            "Replace all articles, books, notebook and progress with \(data.rows.count) entries and \(data.backup?.reading.count ?? 0) articles? Your current library will be backed up."
          ))
      }
      if !invalid.isEmpty || !message.isEmpty { Text(invalid + message).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button(L("取消", "Cancel")) { s.panel = nil }.keyboardShortcut(.cancelAction)
          .buttonStyle(ActionStyle(prominent: false, compact: true))
        Button(
          data.backup == nil ? L("导入", "Import") : L("恢复并替换", "Restore and replace"), action: save
        ).keyboardShortcut(.defaultAction).buttonStyle(ActionStyle(compact: true))
          .disabled(!invalid.isEmpty)
      }
    }.padding(22).frame(width: 610, height: data.backup == nil ? 550 : 200)
      .onAppear { rebuild() }.onChange(of: data.mapping) { rebuild() }.onChange(of: data.name) {
        rebuild()
      }
  }
}
