import SwiftUI

struct ReferencePane: View {
  let word: String
  @EnvironmentObject var s: Store
  @LocalState var term = ""
  @LocalState var rows = [String]()
  @LocalState var articleURL: URL?
  @LocalState var busy = true
  @LocalState var actual = ""
  @LocalState var preferred = ""
  @LocalState var alternate = false
  @LocalState private var hoveringSource = false
  var source: String { preferred.isEmpty ? s.dictionary : preferred }
  var target: String { term.isEmpty ? word : term }
  private var sourceTitle: String {
    if source.hasPrefix("柯林斯COBUILD") { return L("柯林斯双解", "Collins") }
    return source == Reference.system ? L("系统词典", "System Dictionary") : source
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Label(L("词典释义", "Dictionary"), systemImage: "character.book.closed").font(.headline)
          .fixedSize(horizontal: true, vertical: false)
        Spacer()
        Menu {
          ForEach(s.dictionaries, id: \.self) { name in
            Button {
              s.dictionary = name
              preferred = ""
            } label: {
              if source == name {
                Label(
                  name == Reference.system ? L("系统词典", "System Dictionary") : name,
                  systemImage: "checkmark")
              } else {
                Text(name == Reference.system ? L("系统词典", "System Dictionary") : name)
              }
            }
          }
          if !Reference.components(word).isEmpty {
            Divider()
            Menu(L("查看词组中的单词", "Words in this phrase")) {
              ForEach(Reference.components(word), id: \.self) { piece in
                Button(piece) { term = piece }
              }
            }
          }
          Divider()
          Button(L("导入独立词典…", "Import Dictionary…")) { s.addDictionary() }
          Button(L("打开 macOS 词典", "Open macOS Dictionary")) { openDictionary() }
        } label: {
          HStack(spacing: 5) {
            Text(sourceTitle).font(.system(size: 13, weight: .medium))
              .lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.down")
              .font(.system(size: 9, weight: .semibold))
          }
          .foregroundStyle(hoveringSource ? accent : Color.secondary)
          .padding(.horizontal, 7).frame(height: 26)
          .background(
            accent.opacity(hoveringSource ? 0.08 : 0),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
          )
          .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .padding(.trailing, -7)
        .onHover { hoveringSource = $0 }
        .animation(.easeOut(duration: 0.12), value: hoveringSource)
        .accessibilityLabel(L("切换词典", "Switch dictionary"))
        .accessibilityValue(sourceTitle)
        .accessibilityIdentifier("folio.dictionary")
        .help(L("切换词典 · ", "Switch dictionary · ") + source)
      }
      if !term.isEmpty && term.normal != word.normal {
        Button {
          term = ""
        } label: {
          Label(L("返回「\(word)」", "Back to “\(word)”"), systemImage: "chevron.left")
        }.buttonStyle(.plain).foregroundStyle(accent)
      }
      if busy {
        ProgressView().controlSize(.small)
      } else {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(target).font(.system(size: 23, weight: .semibold, design: .serif)).textSelection(
              .enabled)
            if s.scope == .notebook || !term.isEmpty {
              Pronunciation(text: target)
            }
          }
          PersonalStars(word: target).id(target.normal)
          if alternate {
            Label(
              L(
                "参见词条「\(actual.replacingOccurrences(of:"_",with:" "))」",
                "See “\(actual.replacingOccurrences(of:"_",with:" "))”"), systemImage: "info.circle"
            )
            .font(.callout).foregroundStyle(.secondary)
          }
        }
        if rows.isEmpty {
          Text(L("这本词典没有查到「\(target)」。", "No entry for “\(target)” in this dictionary."))
            .foregroundStyle(.secondary)
          ForEach(s.dictionaries.filter { $0 != source }, id: \.self) { name in
            Button(L("查看", "Show ") + name) { preferred = name }
          }
        } else if let url = articleURL {
          Article(url: url, bodyHTML: rows[0]) { next in
            term = next.normal == word.normal ? "" : next
          }.id([source, target])
        } else {
          LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(rows.indices, id: \.self) { i in
              let line = rows[i]
              let example = line.hasPrefix("▸")
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                if source != Reference.system {
                  Text("\(i+1)").font(.callout.monospacedDigit()).foregroundStyle(accent)
                }
                Text(line).font(
                  .system(
                    size: example ? 14 : 16,
                    weight: i == 0 && source == Reference.system ? .medium : .regular)
                )
                .foregroundStyle(example ? Color.secondary : Color.primary).lineSpacing(4).padding(
                  .leading, example ? 10 : 0
                )
                .frame(maxWidth: .infinity, alignment: .leading)
              }
            }
          }.textSelection(.enabled)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
      .onChange(of: s.dictionary) { preferred = "" }
      .task(id: [source, target]) {
        busy = true
        let t = target
        let src = source
        let result = await Task.detached(priority: .userInitiated) {
          DictionaryLookup.resolve(term: t, source: src)
        }.value
        guard !Task.isCancelled else { return }
        articleURL = result.archive
        rows = result.rows
        actual = result.head
        alternate = result.related
        busy = false
      }
  }
  func openDictionary() {
    var c = URLComponents()
    c.scheme = "dict"
    c.host = ""
    c.path = "/" + target
    if let url = c.url { NSWorkspace.shared.open(url) }
  }
}
