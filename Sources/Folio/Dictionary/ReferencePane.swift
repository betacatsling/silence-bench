import SwiftUI

struct ReferencePane: View {
  @Environment(\.benchAccent) private var accent: Color
  @Environment(\.colorScheme) private var scheme
  let word: String
  let scroll: ScrollViewProxy
  var showsHeadword = true
  var usesPreview = true

  private enum Anchor: Hashable {
    case top
    case source(String)
  }

  @EnvironmentObject private var store: Store
  @EnvironmentObject private var settings: AppSettings
  @Environment(\.openSettings) private var openSettings
  @LocalState private var term = ""
  @LocalState private var loaded: (query: DictionaryQuery, hits: [DictionaryLookup])?
  @LocalState private var expandedSources = Set<String>()

  private var target: String { term.isEmpty ? word : term }
  private var query: DictionaryQuery { DictionaryQuery(target, sources: settings.dictionaries) }
  private var matches: [DictionaryLookup]? {
    if let loaded, loaded.query == query { return loaded.hits }
    return DictionaryCache.shared.cached(query)
  }
  private func title(_ name: String) -> String {
    name == Reference.system ? L("系统词典", "System Dictionary") : name
  }

  private func jump(to anchor: Anchor) {
    scroll.scrollTo(anchor, anchor: .top)
  }

  var body: some View {
    let hits = matches
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Label(L("词典释义", "Dictionary"), systemImage: "character.book.closed").font(.headline)
          .fixedSize(horizontal: true, vertical: false)
        Spacer()
        sourceMenu(hits)
      }.id(Anchor.top)
      if !term.isEmpty {
        Button {
          term = ""
        } label: {
          Label(L("返回「\(word)」", "Back to “\(word)”"), systemImage: "chevron.left")
        }.buttonStyle(.plain).foregroundStyle(accent)
      }
      if showsHeadword || !term.isEmpty { heading }
      if hits == nil {
        ProgressView().controlSize(.small)
      } else if let hits, !hits.isEmpty {
        LazyVStack(alignment: .leading, spacing: 26) {
          ForEach(hits, id: \.source) { hit in
            VStack(alignment: .leading, spacing: 12) {
              sectionTitle(hit, first: hit.source == hits.first?.source)
              definition(hit)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(Anchor.source(hit.source))
          }
        }
      } else {
        Text(L("所有词典都没有查到「\(target)」。", "No dictionary contains “\(target)”."))
          .foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: ArticlePreviews.Style.self) { [scheme] geometry in
        ArticlePreviews.Style(width: geometry.size.width, dark: scheme == .dark)
      } action: { style in
        // Both panes can be mounted. Only the column whose rows request
        // previews owns their width, including during a mode change.
        if usesPreview { ArticlePreviews.shared.resize(to: style) }
      }
      .onChange(of: target) { jump(to: .top) }
      .task(id: query) {
        let request = query
        expandedSources.removeAll()
        let hits = await DictionaryCache.shared.load(request)
        guard !Task.isCancelled else { return }
        loaded = (request, hits)
      }
  }

  @ViewBuilder private func metadata(_ info: ArticleHeading) -> some View {
    if !info.pronunciation.isEmpty {
      Text(info.pronunciation).font(.system(size: 16, design: .serif))
        .foregroundStyle(.secondary).textSelection(.enabled)
    }
    if !info.partOfSpeech.isEmpty {
      let violet = Color(nsColor: .systemIndigo)
      Text(info.partOfSpeech).font(.system(size: 12, weight: .semibold))
        .foregroundStyle(violet).padding(.horizontal, 8).padding(.vertical, 3)
        .background(violet.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
    }
  }

  private var heading: some View {
    VStack(spacing: 14) {
      RatedHeadword(
        word: target, size: .reference,
        showsPronunciation: store.scope == .notebook || !term.isEmpty
      ).id(target.normal)
      Divider()
    }
  }

  private func sectionTitle(_ hit: DictionaryLookup, first: Bool) -> some View {
    let back = L("返回词典目录", "Back to dictionaries")
    return HStack(spacing: 10) {
      Text(title(hit.source))
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(accent)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("folio.dictionary.source." + hit.source)
      Rectangle().fill(Color(nsColor: .separatorColor)).frame(minWidth: 12, maxWidth: .infinity)
        .frame(height: 1).layoutPriority(-1).accessibilityHidden(true)
      if !first {
        Button {
          jump(to: .top)
        } label: {
          Image(systemName: "arrow.up.to.line").frame(width: 24, height: 24)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).help(back).accessibilityLabel(back)
      }
    }.padding(.top, 4)
  }

  private func sourceMenu(_ hits: [DictionaryLookup]?) -> some View {
    let label = L("词典目录", "Dictionaries")
    return Menu {
      if let hits {
        ForEach(settings.dictionaries, id: \.self) { name in
          let hit = hits.first { $0.source == name }
          Button(menuTitle(name, hit)) { jump(to: .source(name)) }
            .disabled(hit == nil)
        }
        Divider()
      }
      Button(L("词典优先级…", "Dictionary Priority…")) {
        settings.settingsTab = .dictionaries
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
      Button(L("导入独立词典…", "Import Dictionary…")) { store.addDictionary() }
      Button(L("打开 macOS 词典", "Open macOS Dictionary")) { openDictionary() }
    } label: {
      HStack(spacing: 5) {
        Text(label).font(ControlMetrics.label)
          .lineLimit(1).truncationMode(.middle)
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
      }
      .foregroundStyle(.secondary)
      .padding(.horizontal, 10).frame(height: ControlMetrics.compactHeight)
    }
    .controlMenu(label)
    .accessibilityIdentifier("folio.dictionary")
    .help(L("跳到词典或调整顺序", "Jump to a dictionary or change the order"))
  }

  private func menuTitle(_ name: String, _ hit: DictionaryLookup?) -> String {
    let label = title(name)
    switch hit?.match {
    case .entry: return label
    case .phrase: return label + L(" · 短语", " · Phrase")
    case .example: return label + L(" · 例句", " · Example")
    case .related: return label + L(" · 相关词", " · Related")
    case nil: return label + L(" · 未收录", " · No match")
    }
  }

  @ViewBuilder private func matchNotice(_ hit: DictionaryLookup) -> some View {
    if hit.focus != nil {
      let expanded = expandedSources.contains(hit.source)
      HStack {
        Text(
          (hit.match == .example ? L("例句匹配", "Example") : L("短语释义", "Phrase")) + " · " + hit.head
        )
        .lineLimit(1).foregroundStyle(.secondary)
        Spacer()
        Button(expanded ? L("仅看匹配", "Show match") : L("完整词条", "Full entry")) {
          if expanded {
            expandedSources.remove(hit.source)
          } else {
            expandedSources.insert(hit.source)
          }
        }.buttonStyle(.plain).foregroundStyle(accent).accessibilityIdentifier("folio.fullEntry")
      }.font(.callout)
    } else if hit.head.normal != target.normal {
      Label(L("参见词条「\(hit.head)」", "See “\(hit.head)”"), systemImage: "info.circle")
        .font(.callout).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private func definition(_ hit: DictionaryLookup) -> some View {
    let expanded = expandedSources.contains(hit.source)
    let rows = expanded ? hit.rows : (hit.focus ?? hit.rows)
    if let url = hit.archive, let html = rows.first {
      Article(url: url, bodyHTML: html, term: target, usesPreview: usesPreview) { next in
        term = next.normal == word.normal ? "" : next
      } heading: { info in
        if !info.pronunciation.isEmpty || !info.partOfSpeech.isEmpty {
          HStack(spacing: 10) { metadata(info) }
        }
        matchNotice(hit)
      }.id([hit.source, target, String(expanded), settings.uiLanguage])
    } else {
      matchNotice(hit)
      VStack(alignment: .leading, spacing: 13) {
        ForEach(rows.indices, id: \.self) { i in
          let line = rows[i]
          let example = line.hasPrefix("▸")
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            if hit.source != Reference.system {
              Text("\(i+1)").font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(nsColor: .systemIndigo))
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
