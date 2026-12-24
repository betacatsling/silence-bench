import SwiftUI

extension StudyProgress {
  var counts: String { "\(studied.formatted()) / \(total.formatted())" }
  var studiedLabel: String { L("已学 \(counts)", "\(counts) studied") }

  var percentage: String {
    if studied > 0 && fraction < 0.001 { return "<0.1%" }
    if remaining > 0 && fraction > 0.999 { return ">99.9%" }
    return fraction.formatted(.percent.precision(.fractionLength(0...1)))
  }
}

struct StudyTrack: View {
  let progress: StudyProgress
  let height: CGFloat

  var body: some View {
    GeometryReader { area in
      let width = area.size.width
      Capsule().fill(.primary.opacity(0.15))
        .overlay(alignment: .leading) {
          if progress.studied > 0 {
            Capsule().fill(accent)
              .frame(width: min(width, max(height, width * progress.fraction)))
          }
        }
    }.frame(height: height).accessibilityHidden(true)
  }
}

struct BookProgressSheet: View {
  @EnvironmentObject var s: Store
  @LocalState private var book: String

  init(book: String) {
    _book = LocalState(initialValue: book)
  }

  private var currentChapter: String? {
    if s.practice == nil, let entry = s.current, entry.book == book { return entry["group"] }
    if case .group(book, let group) = s.scope { return group }
    return nil
  }

  var body: some View {
    let progress = s.progress(book)
    let breakdown = s.breakdown(book)
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        Label {
          Text(L("学习进度", "Study Progress")).font(.title2.bold())
        } icon: {
          Image(systemName: "chart.bar.fill").font(.title3).foregroundStyle(accent)
        }.fixedSize()
        Spacer(minLength: 0)
        if s.books.count > 1 {
          Picker(L("词书", "Book"), selection: $book) {
            ForEach(s.books, id: \.self) { Text($0).tag($0) }
          }.labelsHidden().frame(maxWidth: 238, alignment: .trailing).help(book)
        } else {
          Text(book).lineLimit(1).font(.headline).foregroundStyle(.secondary).help(book)
        }
      }
      if progress.total > 0 {
        summary(progress, breakdown)
        if let groups = s.groups[book], !groups.isEmpty {
          chapters(groups, ungrouped: breakdown.ungrouped).id(book)
        }
      } else {
        ContentUnavailableView {
          Label(L("还没有词条", "No entries yet"), systemImage: "book")
        } description: {
          Text(
            L(
              "在原文中划词或导入词条后，就可以开始学习。",
              "Add words while reading or import entries to start studying."))
        }.frame(height: 170)
      }
      HStack(spacing: 10) {
        if progress.total > 0 { schedule(breakdown) }
        Spacer(minLength: 0)
        Button(L("完成", "Done")) { s.panel = nil }.keyboardShortcut(.cancelAction)
        if !s.studying && progress.total > 0 {
          Button {
            s.panel = nil
            s.openBook(book)
          } label: {
            Label(L("学习本书", "Study Book"), systemImage: "play.fill")
              .font(.body.weight(.medium)).padding(.horizontal, 15).frame(height: 30)
          }.buttonStyle(PrimaryActionStyle()).disabled(s.importingBook)
        }
      }
    }.padding(24).frame(width: 500)
  }

  private func summary(_ progress: StudyProgress, _ breakdown: StudyBreakdown) -> some View {
    VStack(spacing: 13) {
      HStack(alignment: .firstTextBaseline) {
        Text(progress.percentage).font(.system(size: 34, weight: .semibold, design: .serif))
          .foregroundStyle(accent)
        Spacer()
        Text(progress.studiedLabel).font(.headline).monospacedDigit()
      }
      StudyTrack(progress: progress, height: 6)
      HStack {
        metric(L("未学", "New"), progress.remaining)
        Spacer()
        metric(L("学习中", "Learning"), breakdown.learning)
        Spacer()
        metric(L("复习中", "Reviewing"), breakdown.reviewing)
      }
    }.padding(18).background(accent.opacity(0.085), in: .rect(cornerRadius: 16))
      .help(
        L(
          "每个词条首次作答后计入已学，复习不重复计数。",
          "Each entry counts once, starting with its first answer."))
  }

  private func metric(_ label: String, _ value: Int) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      Text(label).foregroundStyle(.secondary)
      Text(value, format: .number).fontWeight(.medium).monospacedDigit()
    }.accessibilityElement(children: .combine)
  }

  private func schedule(_ breakdown: StudyBreakdown) -> some View {
    Label {
      if breakdown.due > 0 {
        Text(L("\(breakdown.due.formatted()) 个词条待复习", "\(breakdown.due.formatted()) due now"))
      } else if let next = breakdown.nextReview {
        let date = next.formatted(.dateTime.month().day().hour().minute().locale(s.uiLocale))
        Text(L("下次复习 \(date)", "Next review \(date)"))
      } else {
        Text(L("尚未开始学习", "Not started yet"))
      }
    } icon: {
      Image(systemName: "clock.arrow.circlepath")
        .foregroundStyle(breakdown.due > 0 ? Color.green : .secondary)
    }.font(.callout).foregroundStyle(.secondary)
  }

  private func chapters(_ groups: [String], ungrouped: StudyProgress) -> some View {
    let rows = ungrouped.total == 0 ? groups : groups + [""]
    let selected = currentChapter
    return VStack(spacing: 5) {
      HStack {
        Text(L("篇章进度", "Chapters")).font(.headline)
        Text(L("共 \(groups.count) 篇", "\(groups.count) total")).foregroundStyle(.secondary)
          .font(.callout)
        Spacer()
        Text(L("已学 / 总数", "Studied / Total")).foregroundStyle(.secondary).font(.callout)
          .padding(.trailing, s.studying ? 0 : 34)
      }.padding(.horizontal, 8)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(rows, id: \.self) { group in
              chapter(group, progress: group.isEmpty ? ungrouped : s.progress(book, group: group))
                .background(
                  group == selected ? accent.opacity(0.085) : .clear,
                  in: .rect(cornerRadius: 8))
            }
          }
        }.frame(height: CGFloat(min(rows.count, 6)) * 34).scrollBounceBehavior(.basedOnSize)
          .onAppear {
            if let selected, let i = rows.firstIndex(of: selected), i >= 6 {
              // Start at a row boundary so the first and last titles remain legible.
              proxy.scrollTo(rows[min(i - 2, rows.count - 6)], anchor: .top)
            }
          }
      }
    }
  }

  private func chapter(_ group: String, progress: StudyProgress) -> some View {
    let title =
      group.isEmpty ? L("未分组", "Ungrouped") : group.replacingOccurrences(of: "　", with: " ")
    return HStack(spacing: 10) {
      Text(title).lineLimit(1).help(title)
      Spacer(minLength: 0)
      StudyTrack(progress: progress, height: 4).frame(width: 80)
      Text(progress.counts).monospacedDigit().foregroundStyle(.secondary)
        .font(.callout).frame(minWidth: 72, alignment: .trailing)
        .padding(.trailing, group.isEmpty && !s.studying ? 34 : 0)
      if !s.studying && !group.isEmpty {
        Button {
          s.panel = nil
          s.openBook(book, group: group)
        } label: {
          Image(systemName: "play.circle").font(.system(size: 16)).foregroundStyle(accent)
            .frame(width: 24, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(s.importingBook)
          .help(L("从这篇开始学习", "Study from this chapter"))
          .accessibilityLabel(L("从\(group)开始学习", "Study from \(group)"))
      }
    }.padding(.horizontal, 8).frame(height: 34)
  }
}
