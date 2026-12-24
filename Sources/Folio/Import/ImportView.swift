import SwiftUI

struct ImportView: View {
  @EnvironmentObject private var store: Store
  @LocalState var data: SheetData
  @LocalState private var update = false
  @LocalState private var fill = false
  @LocalState private var message = ""
  @LocalState private var preview: BookImport?

  private func rebuild() {
    do {
      preview = try BookImport(data, in: store.library)
      message = ""
    } catch {
      message = error.localizedDescription
      preview = nil
    }
  }

  private func save() {
    guard let preview else { return }
    do {
      try store.importBook(preview, update: update, fill: fill)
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
                  Text(L("保留原列", "Keep column")).tag(SheetData.Column.original)
                  Text(L("忽略", "Ignore")).tag(SheetData.Column.ignore)
                  Divider()
                  ForEach(EntryField.allCases) { field in
                    Text(field.title).tag(SheetData.Column.field(field))
                  }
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
        if let preview {
          Text(
            L(
              "有效 \(preview.valid) 条 · 与现有词条匹配 \(preview.matched) 条 · 空词跳过 \(preview.skipped) 行",
              "\(preview.valid) valid · \(preview.matched) matched · \(preview.skipped) skipped"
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
      if !message.isEmpty { Text(message).foregroundStyle(.red) }
      SheetActions(
        confirmTitle: data.backup == nil ? L("导入", "Import") : L("恢复并替换", "Restore and replace"),
        disabled: preview == nil, cancel: { store.panel = nil }, confirm: save
      ).frame(maxWidth: .infinity, alignment: .trailing)
    }.padding(22).frame(width: 610, height: data.backup == nil ? 550 : 200)
      .onAppear { rebuild() }.onChange(of: data.mapping) { rebuild() }.onChange(of: data.name) {
        rebuild()
      }
  }
}
