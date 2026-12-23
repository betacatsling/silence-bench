import SwiftUI

struct Page: View {
  @EnvironmentObject var s: Store
  let e: Entry
  var revealed = true
  var studying = false
  var example: Text {
    e["example"].components(separatedBy: "**").enumerated().reduce(Text("")) { x, p in
      x + (p.offset % 2 == 1 ? Text(p.element).bold().foregroundColor(accent) : Text(p.element))
    }
  }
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
            Text(e["meaning"]).font(.system(size: 19, weight: .medium))
          }
          if !e["definition"].isEmpty {
            Text(e["definition"]).font(.system(size: 16)).lineSpacing(4).foregroundStyle(.secondary)
          }
        }
      }
      if !e["example"].isEmpty || !e["scene"].isEmpty || !e["source"].isEmpty
        || !e["translation"].isEmpty
      {
        VStack(alignment: .leading, spacing: 13) {
          HStack {
            Image(systemName: "quote.opening").foregroundStyle(accent)
            Text([e["source"], e["scene"]].filter { !$0.isEmpty }.joined(separator: "  ›  ")).font(
              .callout.weight(.medium)
            ).foregroundStyle(.secondary)
            Spacer()
            if let original {
              Button {
                NSWorkspace.shared.open(original)
              } label: {
                Image(systemName: "arrow.up.forward.square").foregroundStyle(accent)
              }.buttonStyle(.plain).help(L("打开原文", "Open source"))
            }
            if !e["example"].isEmpty { Pronunciation(text: e["example"], sentence: true) }
          }
          if !e["example"].isEmpty {
            example.font(.system(size: 21, design: .serif)).lineSpacing(5)
          }
          if revealed && !e["translation"].isEmpty {
            Text(e["translation"]).font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(
              4)
          }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(
          accent.opacity(0.085), in: .rect(cornerRadius: 16))
      }
      if revealed {
        ForEach((["note", "tags"] + e.extra).filter { !e[$0].isEmpty && $0 != "原文路径" }, id: \.self)
        { k in
          VStack(alignment: .leading, spacing: 8) {
            Label(
              k == "note" ? L("笔记", "Notes") : k == "tags" ? L("标签", "Tags") : k,
              systemImage: k == "note" ? "note.text" : "tag"
            ).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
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
