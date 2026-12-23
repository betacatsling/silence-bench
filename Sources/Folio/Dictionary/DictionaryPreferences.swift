import SwiftUI

struct DictionaryPreferences: View {
  @EnvironmentObject private var store: Store
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(L("词典优先级", "Dictionary Priority")).font(.headline)
      Text(
        L(
          "拖动词典或点击箭头调整顺序。自动查词优先显示完整词条和短语释义，再显示例句和相关单词。",
          "Drag or use the arrows to reorder. Entries and phrase definitions come before examples and related words."
        )
      )
      .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      List {
        ForEach(store.dictionaries, id: \.self) { name in
          if let index = store.dictionaries.firstIndex(of: name) {
            HStack(spacing: 10) {
              Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
              Text("\(index+1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 17)
              Text(name == Reference.system ? L("系统词典", "System Dictionary") : name)
                .lineLimit(1).truncationMode(.middle).help(name)
              Spacer(minLength: 0)
              arrow(up: true, index: index)
              arrow(up: false, index: index)
            }.padding(.vertical, 6).contentShape(Rectangle())
          }
        }.onMove { from, to in store.dictionaries.move(fromOffsets: from, toOffset: to) }
      }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 9))
      HStack {
        Button {
          store.addDictionary()
        } label: {
          Label(L("导入词典…", "Import Dictionary…"), systemImage: "plus")
        }.disabled(store.indexing)
        Spacer()
        Text(L("切换词典只影响当前词条", "Manual selection applies to this entry only."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }.padding(22)
  }
  private func arrow(up: Bool, index: Int) -> some View {
    let next = index + (up ? -1 : 1)
    let title = up ? L("上移", "Move up") : L("下移", "Move down")
    return Button {
      guard store.dictionaries.indices.contains(next) else { return }
      store.dictionaries.swapAt(index, next)
    } label: {
      Image(systemName: up ? "chevron.up" : "chevron.down")
        .font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22)
        .contentShape(Rectangle())
    }.buttonStyle(.borderless).help(title).accessibilityLabel(title)
      .accessibilityIdentifier("folio.order.\(index).\(up ? "up" : "down")")
      .disabled(!store.dictionaries.indices.contains(next))
  }
}
