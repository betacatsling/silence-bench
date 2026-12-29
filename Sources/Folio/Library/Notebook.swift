import SwiftUI

struct NotebookAction: View {
  @Environment(\.benchAccent) private var accent: Color
  @EnvironmentObject private var store: Store
  let word: String
  var source: NotebookExcerpt?
  var body: some View {
    let item = store.library.notebook?[word.normal]
    let saved = source.map { item?.saved($0) != nil } ?? (item != nil)
    let title =
      saved
      ? L("已加入", "Added") : item == nil ? L("加入单词本", "Add to Notebook") : L("收录本句", "Save passage")
    IconAction(symbol: saved ? "star.fill" : "star", title: title) {
      store.addToNotebook(word, excerpt: source)
    }
    .id(word)
    .foregroundStyle(saved ? Color.orange : accent)
    .controlSurface(saved ? .neutral : .accent).disabled(saved)
    .accessibilityIdentifier("folio.add-to-notebook")
    .help(
      saved
        ? L("已在单词本中，可在下方调整星级", "Already in the notebook. Adjust the rating below.")
        : title)
  }
}

struct PersonalStars: View {
  @EnvironmentObject private var store: Store
  @Environment(\.accessibilityReduceMotion) private var reduced
  let word: String
  var source: NotebookExcerpt?
  @LocalState private var preview: Int?
  var body: some View {
    let saved = store.library.personalStars(word)
    HStack(spacing: 0) {
      ForEach(1...5, id: \.self) { n in
        let filled = n <= (preview ?? saved)
        let action = saved == n ? L("取消个人星级", "Clear rating") : L("标为\(n)星", "Rate \(n) out of 5")
        Button {
          preview = nil
          store.mark(word, saved == n ? 0 : n, excerpt: source)
        } label: {
          Image(systemName: filled ? "star.fill" : "star")
            .font(ControlMetrics.icon)
            .foregroundStyle(filled ? Color.orange : Color.secondary.opacity(0.65))
            .scaleEffect(preview == n && !reduced ? 1.18 : 1)
            .offset(y: preview == n && !reduced ? -2 : 0)
            .animation(Motion.Response.release.animation(reduced: reduced), value: preview)
            .symbolEffect(.bounce, options: .speed(1.4), value: !reduced && saved == n)
            .frame(width: 22, height: 28)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
          .onHover { inside in
            if inside { preview = n } else if preview == n { preview = nil }
          }
          .help(action + L(" · 只用于单词本", " · Notebook only"))
          .accessibilityLabel(action)
          .accessibilityIdentifier("personal-stars-\(n)")
      }
    }
    .padding(.horizontal, 7).padding(.vertical, 1)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L("我的星级", "My rating"))
    .accessibilityValue(saved == 0 ? L("未评星", "Unrated") : L("\(saved) 星", "\(saved) stars"))
  }
}

struct NotebookList: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @EnvironmentObject private var store: Store
  var body: some View {
    VStack(spacing: 0) {
      Picker(L("星级", "Rating"), selection: $store.notebookFilter) {
        Text(L("全部星级", "All ratings")).tag(0)
        ForEach((1...5).reversed(), id: \.self) { n in Text(L("\(n) 星", "\(n) stars")).tag(n) }
      }.labelsHidden().padding(.horizontal, 10).padding(.bottom, 8).accessibilityLabel(
        L("星级筛选", "Filter by rating"))
      if let draft = store.newWordDraft {
        WordDraftRow(draft: draft).transition(.move(edge: .top).combined(with: .opacity))
      }
      ScrollViewReader { proxy in
        List(store.marked, selection: $store.notebookSelection) { item in
          WordListRow(word: item.word, selected: store.notebookSelection == item.id, lines: 2) {
            EmptyView()
          } subtitle: {
            HStack(spacing: 2) {
              ForEach(0..<item.stars, id: \.self) { _ in Image(systemName: "star.fill") }
            }.font(.system(size: 11)).foregroundStyle(.orange).accessibilityLabel(
              L("\(item.stars) 星", "\(item.stars) stars"))
          }.tag(item.id)
            .prefetchDictionary(item.word)
            .contextMenu {
              ForEach((1...5).reversed(), id: \.self) { n in
                Button(L("标为\(n)星", "Rate \(n) out of 5")) { store.mark(item.word, n) }
              }
              Divider()
              Button(L("移出单词本", "Remove from Notebook")) { store.mark(item.word, 0) }
            }
        }.listStyle(.inset).scrollContentBackground(.hidden)
          .modifier(WordSelectionTrack(selection: store.notebookSelection))
          .onChange(of: store.notebookSelection) { _, key in
            if let key { proxy.scrollTo(key) }
          }
      }
    }.animation(Motion.selection.animation(reduced: reduced), value: store.newWordDraft == nil)
  }
}

struct NotebookDetail: View {
  @EnvironmentObject private var store: Store
  var body: some View {
    if let key = store.notebookSelection, let item = store.library.notebook?[key] {
      let word = item.word
      WordDetail(word: word, showsHeadword: false) {
        RatedHeadword(word: word, size: .compact)
        let snippets = item.excerpts ?? []
        NotebookFields(word: word, source: snippets.first ?? NotebookExcerpt(), link: true)
        ForEach(snippets.dropFirst()) { snippet in
          Divider()
          NotebookFields(word: word, source: snippet, link: true)
        }
      }.id(key)
    } else if store.library.notebook?.isEmpty != false {
      ContentUnavailableView(
        L("单词本", "Notebook"), systemImage: "star",
        description: Text(
          L(
            "点击五角星收录单词，或在词典中评分，就能在这里查看。",
            "Use the star button or rate a dictionary word to save it here."
          )))
    } else {
      ContentUnavailableView(
        L("没有匹配的单词", "No matching words"), systemImage: "text.magnifyingglass",
        description: Text(L("试试其他星级或搜索词。", "Try another rating or search term.")))
    }
  }
}
