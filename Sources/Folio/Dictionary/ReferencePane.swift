import SwiftUI

struct ReferencePane: View {
  let word: String
  @EnvironmentObject private var s: Store
  @Environment(\.openSettings) private var openSettings
  @LocalState private var term = ""
  @LocalState private var hits = [DictionaryLookup]()
  @LocalState private var manual: String?
  @LocalState private var loaded: [String] = []
  @LocalState private var expanded = false
  @LocalState private var hoveringSource = false

  private var target: String { term.isEmpty ? word : term }
  private var query: [String] { [target] + s.dictionaries }
  private var busy: Bool { query != loaded }
  private var result: DictionaryLookup? {
    guard !busy else { return nil }
    return hits.first { $0.source == manual } ?? hits.first
  }
  private func title(_ name: String) -> String {
    if name.hasPrefix("柯林斯COBUILD") { return L("柯林斯双解", "Collins") }
    return name == Reference.system ? L("系统词典", "System Dictionary") : name
  }
  private var sourceTitle: String {
    result.map { title($0.source) } ?? L("自动查词", "Automatic")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Label(L("词典释义", "Dictionary"), systemImage: "character.book.closed").font(.headline)
          .fixedSize(horizontal: true, vertical: false)
        Spacer()
        sourceMenu
      }
      if !term.isEmpty {
        Button {
          term = ""
        } label: {
          Label(L("返回「\(word)」", "Back to “\(word)”"), systemImage: "chevron.left")
        }.buttonStyle(.plain).foregroundStyle(accent)
      }
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text(target).font(.system(size: 23, weight: .semibold, design: .serif)).textSelection(
            .enabled)
          if s.scope == .notebook || !term.isEmpty { Pronunciation(text: target) }
        }
        PersonalStars(word: target).id(target.normal)
      }
      if busy {
        ProgressView().controlSize(.small)
      } else if let hit = result {
        definition(hit)
      } else {
        Text(L("所有词典都没有查到「\(target)」。", "No dictionary contains “\(target)”."))
          .foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
      .task(id: query) {
        let request = query
        let t = target
        let sources = s.dictionaries
        manual = nil
        expanded = false
        let work = Task.detached(priority: .userInitiated) {
          DictionaryLookup.search(term: t, sources: sources)
        }
        let matches = await withTaskCancellationHandler {
          await work.value
        } onCancel: {
          work.cancel()
        }
        guard !Task.isCancelled else { return }
        hits = matches
        loaded = request
      }
  }

  private var sourceMenu: some View {
    Menu {
      Button {
        manual = nil
        expanded = false
      } label: {
        item(L("自动查词", "Automatic"), selected: manual == nil)
      }
      if !busy {
        Divider()
        ForEach(s.dictionaries, id: \.self) { name in
          let hit = hits.first { $0.source == name }
          Button {
            manual = name
            expanded = false
          } label: {
            item(menuTitle(name, hit), selected: manual == name)
          }.disabled(hit == nil)
        }
      }
      Divider()
      Button(L("词典优先级…", "Dictionary Priority…")) {
        s.settingsTab = 2
        openSettings()
      }
      if !Reference.components(word).isEmpty {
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
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
      }
      .foregroundStyle(hoveringSource ? accent : Color.secondary)
      .padding(.horizontal, 7).frame(height: 26)
      .background(accent.opacity(hoveringSource ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7))
      .contentShape(Rectangle())
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    .padding(.trailing, -7)
    .onHover { hoveringSource = $0 }
    .animation(.easeOut(duration: 0.12), value: hoveringSource)
    .accessibilityLabel(L("切换词典", "Switch dictionary")).accessibilityValue(sourceTitle)
    .accessibilityIdentifier("folio.dictionary")
    .help(L("切换词典 · ", "Switch dictionary · ") + (result?.source ?? sourceTitle))
  }

  @ViewBuilder private func item(_ text: String, selected: Bool) -> some View {
    if selected { Label(text, systemImage: "checkmark") } else { Text(text) }
  }
  private func menuTitle(_ name: String, _ hit: DictionaryLookup?) -> String {
    let label = name == Reference.system ? title(name) : name
    switch hit?.match {
    case .entry: return label
    case .phrase: return label + L(" · 短语", " · Phrase")
    case .example: return label + L(" · 例句", " · Example")
    case .related: return label + L(" · 相关词", " · Related")
    case nil: return label + L(" · 未收录", " · No match")
    }
  }

  @ViewBuilder private func definition(_ hit: DictionaryLookup) -> some View {
    let rows = expanded ? hit.rows : (hit.focus ?? hit.rows)
    if hit.focus != nil {
      HStack {
        Text(
          (hit.match == .example ? L("例句匹配", "Example") : L("短语释义", "Phrase")) + " · " + hit.head
        )
        .lineLimit(1).foregroundStyle(.secondary)
        Spacer()
        Button(expanded ? L("仅看匹配", "Show match") : L("完整词条", "Full entry")) {
          expanded.toggle()
        }.buttonStyle(.plain).foregroundStyle(accent).accessibilityIdentifier("folio.fullEntry")
      }.font(.callout)
    } else if hit.head.normal != target.normal {
      Label(L("参见词条「\(hit.head)」", "See “\(hit.head)”"), systemImage: "info.circle")
        .font(.callout).foregroundStyle(.secondary)
    }
    if let url = hit.archive, let html = rows.first {
      Article(url: url, bodyHTML: html) { next in
        term = next.normal == word.normal ? "" : next
      }.id([hit.source, target, String(expanded)])
    } else {
      LazyVStack(alignment: .leading, spacing: 10) {
        ForEach(rows.indices, id: \.self) { i in
          let line = rows[i]
          let example = line.hasPrefix("▸")
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            if hit.source != Reference.system {
              Text("\(i+1)").font(.callout.monospacedDigit()).foregroundStyle(accent)
            }
            Text(line).font(
              .system(
                size: example ? 14 : 16,
                weight: i == 0 && hit.source == Reference.system ? .medium : .regular)
            )
            .foregroundStyle(example ? Color.secondary : Color.primary)
            .lineSpacing(4).padding(.leading, example ? 10 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }.textSelection(.enabled)
    }
  }

  private func openDictionary() {
    var c = URLComponents()
    c.scheme = "dict"
    c.host = ""
    c.path = "/" + target
    if let url = c.url { NSWorkspace.shared.open(url) }
  }
}
