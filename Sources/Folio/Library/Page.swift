import SwiftUI

struct Page: View {
  @EnvironmentObject var s: Store
  let e: Entry
  var revealed = true
  var studying = false
  var original: URL? {
    SourceLinks.resolve(e["原文路径"], book: e.book)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Label(e["group"].isEmpty ? e.book : e["group"], systemImage: "book.closed").font(
            .callout.weight(.medium)
          ).foregroundStyle(.secondary)
          Spacer()

        }
        HStack(alignment: .firstTextBaseline, spacing: 14) {
          Text(e.word).font(.system(size: 42, weight: .semibold, design: .serif))
            .minimumScaleFactor(0.7)

        }
        HStack(spacing: 14) {
          if !e["ipa"].isEmpty {
            Text(e["ipa"]).foregroundStyle(.secondary).font(.system(size: 17))
          }
          Pronunciation(text: e.word)
        }
      }
      if revealed && (!e["meaning"].isEmpty || !e["definition"].isEmpty) {
        ContextMeaning(e: e)
      }
      let points = s.origins(e)
      if !e["example"].isEmpty || !e["scene"].isEmpty || !e["source"].isEmpty
        || !e["translation"].isEmpty || !points.isEmpty
      {
        VStack(alignment: .leading, spacing: 13) {
          HStack {
            Image(systemName: "quote.opening").foregroundStyle(accent)
            Text([e["source"], e["scene"]].filter { !$0.isEmpty }.joined(separator: "  ›  ")).font(
              .callout.weight(.medium)
            ).foregroundStyle(.secondary)
            Spacer()
            if !points.isEmpty {
              if points.count == 1, let point = points.first {
                Button {
                  s.reading = point
                } label: {
                  Label(L("原文", "Read"), systemImage: "text.viewfinder").fixedSize()
                }.buttonStyle(.plain).foregroundStyle(accent)
              } else {
                Menu(L("原文 \(points.count) 处", "Show in text · \(points.count)")) {
                  ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                    if let a = s.article(point.articleID),
                      let mark = a.marks.first(where: { $0.id == point.markID })
                    {
                      Button("\(index+1) · \(a.title)  \(a.scene(at:mark.range.location))") {
                        s.reading = point
                      }
                    }
                  }
                }.fixedSize()
              }
            }
            if let original {
              Button {
                NSWorkspace.shared.open(original)
              } label: {
                Image(systemName: "arrow.up.forward.square").foregroundStyle(accent)
              }.buttonStyle(.plain).help(L("打开原文", "Open source"))
            }
          }
          if !e["example"].isEmpty {
            SpokenExample(text: e["example"])
          }
          if revealed && !e["translation"].isEmpty {
            Text(e["translation"]).font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(
              4)
          }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(
          accent.opacity(0.085), in: .rect(cornerRadius: 16))
      }
      if revealed {
        if !studying, let saved = s.library.notebook?[e.word.normal]?.saved(s.notebookSource(e)) {
          NotebookFields(word: e.word, source: saved, showExample: false)
        }
        NoteSection(entry: e).id(e.id)
        ForEach((["tags"] + e.extra).filter { !e[$0].isEmpty && $0 != "原文路径" }, id: \.self) { k in
          VStack(alignment: .leading, spacing: 8) {
            Label(k == "tags" ? L("标签", "Tags") : k, systemImage: "tag")
              .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            Text(e[k]).font(.system(size: 15)).lineSpacing(5)
          }
        }
        if !studying {
          Divider()
          HStack {
            Image(systemName: "clock.arrow.circlepath")
            if let c = e.card {
              Text(
                L(
                  "已练习 \(c.reps) 次 · 下次复习 \(c.due.formatted(.dateTime.year().month().day().hour().minute().locale(s.uiLocale)))",
                  "Reviews: \(c.reps) · Next review \(c.due.formatted(.dateTime.year().month().day().hour().minute().locale(s.uiLocale)))"
                ))
            } else {
              Text(L("新词 · 尚未学习", "New word · Not studied yet"))
            }
          }.foregroundStyle(.secondary).font(.callout)
        }
      }
    }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct ContextMeaning: View {
  let e: Entry
  var compact = false
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Label(
        e["example"].isEmpty ? L("词书释义", "Book definition") : L("本句释义", "In this context"),
        systemImage: "text.quote"
      ).font(.headline)
        .foregroundStyle(accent)
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        if !e["pos"].isEmpty {
          Text(e["pos"]).italic().foregroundStyle(accent).font(
            .system(size: 17, design: .serif))
        }
        Text(e["meaning"]).font(.system(size: compact ? 17 : 19, weight: .medium))
      }
      if !e["definition"].isEmpty {
        Text(e["definition"]).font(.system(size: compact ? 15 : 16)).lineSpacing(4).foregroundStyle(
          .secondary)
      }
    }
  }
}
