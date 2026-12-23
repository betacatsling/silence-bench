import SwiftUI

struct NotebookAction: View {
  @EnvironmentObject private var s: Store
  let word: String
  var source: NotebookExcerpt?
  var body: some View {
    let item = s.library.notebook?[word.normal]
    let saved = source.map { item?.saved($0) != nil } ?? (item != nil)
    let title =
      saved
      ? L("已加入", "Added") : item == nil ? L("加入单词本", "Add to Notebook") : L("收录本句", "Save passage")
    Button {
      s.addToNotebook(word, excerpt: source)
    } label: {
      HStack(spacing: 5) {
        Image(systemName: saved ? "star.fill" : "star")
          .foregroundStyle(saved ? Color.orange : accent)
        Text(title).lineLimit(1).minimumScaleFactor(0.8)
      }.font(.system(size: 13, weight: .medium))
        .foregroundStyle(saved ? Color.secondary : accent)
        .padding(.horizontal, 11).frame(height: 34).contentShape(Capsule())
    }.buttonStyle(.plain).controlSurface().disabled(saved)
      .accessibilityIdentifier("folio.add-to-notebook")
      .help(
        saved
          ? L("已在单词本中，可在下方调整星级", "Already in the notebook. Adjust the rating below.")
          : L("将原句和出处存入单词本", "Save this passage to the notebook"))
  }
}

struct PersonalStars: View {
  @EnvironmentObject var s: Store
  let word: String
  var source: NotebookExcerpt?
  @LocalState private var preview: Int?
  var body: some View {
    let saved = s.library.personalStars(word)
    HStack(spacing: 0) {
      ForEach(1...5, id: \.self) { n in
        let filled = n <= (preview ?? saved)
        let action = saved == n ? L("取消个人星级", "Clear rating") : L("标为\(n)星", "Rate \(n) out of 5")
        Button {
          preview = nil
          s.mark(word, saved == n ? 0 : n, excerpt: source)
        } label: {
          Image(systemName: filled ? "star.fill" : "star")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(filled ? Color.orange : Color.secondary.opacity(0.65))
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
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L("我的星级", "My rating"))
    .accessibilityValue(saved == 0 ? L("未评星", "Unrated") : L("\(saved) 星", "\(saved) stars"))
  }
}

struct NotebookList: View {
  @EnvironmentObject var s: Store
  var body: some View {
    VStack(spacing: 0) {
      Picker(L("星级", "Rating"), selection: $s.notebookFilter) {
        Text(L("全部星级", "All ratings")).tag(0)
        ForEach((1...5).reversed(), id: \.self) { n in Text(L("\(n) 星", "\(n) stars")).tag(n) }
      }.labelsHidden().padding(.horizontal, 10).padding(.bottom, 8).accessibilityLabel(
        L("星级筛选", "Filter by rating"))
      List(s.marked, selection: $s.notebookSelection) { item in
        VStack(alignment: .leading, spacing: 5) {
          Text(item.word).font(.system(size: 15, weight: .medium)).lineLimit(2)
          HStack(spacing: 2) {
            ForEach(0..<item.stars, id: \.self) { _ in Image(systemName: "star.fill") }
          }.font(.system(size: 11)).foregroundStyle(.orange).accessibilityLabel(
            L("\(item.stars) 星", "\(item.stars) stars"))
        }.padding(.vertical, 6).tag(item.id)
          .contextMenu {
            ForEach((1...5).reversed(), id: \.self) { n in
              Button(L("标为\(n)星", "Rate \(n) out of 5")) { s.mark(item.word, n) }
            }
            Divider()
            Button(L("移出单词本", "Remove from Notebook")) { s.mark(item.word, 0) }
          }
      }.listStyle(.inset)
    }
  }
}

struct NotebookDetail: View {
  @EnvironmentObject var s: Store
  var body: some View {
    if let key = s.notebookSelection, let item = s.library.notebook?[key] {
      let word = item.word
      ScrollViewReader { scroll in
        ScrollView {
          VStack(alignment: .leading, spacing: 22) {
            HStack {
              Text(word).font(.system(size: 38, weight: .semibold, design: .serif)).textSelection(
                .enabled)
              Spacer()
              PersonalStars(word: word).fixedSize()
            }
            Pronunciation(text: word)
            let snippets = item.excerpts ?? []
            NotebookFields(word: word, source: snippets.first ?? NotebookExcerpt(), link: true)
            Divider()
            ForEach(snippets.dropFirst()) { snippet in
              NotebookFields(word: word, source: snippet, link: true)
              Divider()
            }
            ReferencePane(word: word, scroll: scroll, showsHeadword: false)
          }.frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, 38).padding(.vertical, 30).frame(maxWidth: .infinity)
        }
      }.id(key)
    } else if s.library.notebook?.isEmpty != false {
      ContentUnavailableView(
        L("单词本", "Notebook"), systemImage: "star",
        description: Text(
          L(
            "在词典里给单词标上星级，就能在这里练习。练习不改变词书的复习时间。",
            "Rate a dictionary word to practise it here without changing its review schedule."
          )))
    } else {
      ContentUnavailableView(
        L("没有匹配的单词", "No matching words"), systemImage: "text.magnifyingglass",
        description: Text(L("试试其他星级或搜索词。", "Try another rating or search term.")))
    }
  }
}
