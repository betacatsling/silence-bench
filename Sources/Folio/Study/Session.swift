import FSRS
import SwiftUI

struct Session: View {
  @EnvironmentObject var s: Store
  @LocalState var shown = false
  @AppStorage("showProgress") var showProgress = true
  @AppStorage("showExample") var showExample = true
  @LocalState var message = ""

  private func handleKey(_ event: NSEvent) -> Bool {
    guard s.studying, s.current != nil, s.panel == nil, s.error == nil,
      s.removing == nil, s.removingBook == nil,
      let key = KeyboardShortcut(event: event),
      let action = s.shortcuts.studyAction(for: key, revealed: shown)
    else { return false }
    if !event.isARepeat { perform(action) }
    return true
  }

  private func perform(_ action: ShortcutAction) {
    switch action {
    case .reveal: shown = true
    case .missed: rate(.again)
    case .known: rate(.good)
    default: s.performWordAction(action)
    }
  }
  func rate(_ grade: Rating) {
    guard shown else { return }
    do {
      try s.answer(grade)
      shown = false
      message = ""
    } catch { message = error.localizedDescription }
  }

  private func answerDescription(_ action: ShortcutAction, entry: Entry) -> String {
    if s.practice != nil {
      return action == .known
        ? L("记得，继续练习", "Got it. Continue practising.")
        : L("忘了，本轮结束后可重练", "Missed. Try again at the end of this round.")
    }
    let time = interval(entry, action == .known ? .good : .again)
    return L("\(action.title)，\(time)后复习", "\(action.title), review in \(time)")
  }
  func interval(_ entry: Entry, _ grade: Rating) -> String {
    let now = Date()
    guard let due = try? StudyPlan.review(entry, grade: grade, at: now).card?.due
    else { return "" }
    let minutes = max(1, Int((due.timeIntervalSince(now) / 60).rounded()))
    if minutes >= 1440 { return L("\(minutes/1440) 天", "\(minutes/1440)d") }
    return minutes >= 60
      ? L("\(minutes/60) 小时", "\(minutes/60)h") : L("\(minutes) 分钟", "\(minutes) min")
  }
  var body: some View {
    VStack(spacing: 0) {
      if let e = s.current {
        ZStack {
          if showProgress {
            HStack(spacing: 9) {
              Text(
                s.practice != nil
                  ? L("单词本练习", "Notebook practice")
                  : e.card == nil ? L("新词", "New") : L("复习", "Review"))
              Capsule().fill(Color.primary.opacity(0.10))
                .frame(width: 116, height: 4)
                .overlay(alignment: .leading) {
                  Capsule().fill(accent)
                    .frame(
                      width: 116 * CGFloat(s.position + 1) / CGFloat(max(1, s.sessionCount)),
                      height: 4
                    )
                    .animation(.easeOut(duration: 0.2), value: s.position)
                }.accessibilityHidden(true)
              Text("\(s.position+1) / \(s.sessionCount)").monospacedDigit()
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
          }
          HStack(spacing: 8) {
            Button {
              s.browse()
            } label: {
              Label(L("资料库", "Library"), systemImage: "chevron.left")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .frame(height: 32).contentShape(Rectangle())
            }.buttonStyle(.plain).help(s.shortcuts.help(.library))
            Spacer()
            if s.indexing { ProgressView().controlSize(.small) }
            HStack(spacing: 4) {
              Menu {
                BookOptions()
              } label: {
                Image(systemName: "book.closed").font(.system(size: 15, weight: .medium))
                  .foregroundStyle(.secondary).frame(width: 30, height: 32)
              }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .help(s.studyTitle).accessibilityLabel(L("切换词书", "Switch Book"))
              if s.practice == nil { BookmarkControl(entry: e) }
            }.padding(.horizontal, 5).padding(.vertical, 1).controlSurface()
          }.padding(.leading, 92).padding(.trailing, 20)
        }.frame(height: 58)
        Group {
          if shown { back(e) } else { front(e) }
        }.id(e.id).frame(maxWidth: .infinity, maxHeight: .infinity)
        if !message.isEmpty { Text(message).foregroundStyle(.red) }
        actions(e).padding(.horizontal, 24).padding(.vertical, 25)
      } else if let round = s.practice {
        practiceSummary(round)
      } else {
        endView
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(nsColor: .textBackgroundColor))
    .background { WindowKeyHandler(handle: handleKey) }
    .onChange(of: s.position) { s.voicePlayer.stop() }
    .onDisappear { s.voicePlayer.stop() }
    .onExitCommand { if shown { shown = false } else { s.browse() } }
  }
  func front(_ e: Entry) -> some View {
    GeometryReader { geo in
      ScrollView {
        VStack(spacing: 0) {
          Spacer(minLength: 20)
          if !e["group"].isEmpty {
            Text(e["group"]).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
              .padding(.bottom, 18)
          }
          Text(e.word).font(.system(size: 66, weight: .semibold, design: .serif))
            .minimumScaleFactor(0.55).multilineTextAlignment(.center).textSelection(.enabled)
          HStack(spacing: 12) {
            if !e["ipa"].isEmpty {
              Text(e["ipa"]).font(.system(size: 21)).foregroundStyle(.secondary)
            }
            Pronunciation(text: e.word)
          }.padding(.top, 12)
          if showExample && !e["example"].isEmpty {
            Spacer().frame(height: 44)
            Page(e: e).example.font(.system(size: 27, design: .serif)).multilineTextAlignment(
              .center
            ).lineSpacing(6).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
              Text([e["source"], e["scene"]].filter { !$0.isEmpty }.joined(separator: "  ›  "))
                .font(.system(size: 14)).foregroundStyle(.secondary)
              Pronunciation(text: e["example"], sentence: true)
            }.padding(.top, 16)
          }
          Spacer(minLength: 30)
        }.frame(maxWidth: 770, minHeight: geo.size.height).padding(.horizontal, 32).frame(
          maxWidth: .infinity)
      }
    }
  }
  @ViewBuilder func back(_ e: Entry) -> some View {
    if s.practice != nil && e.book.isEmpty {
      ScrollView {
        ReferencePane(word: e.word).padding(28).frame(maxWidth: 720)
      }.frame(maxWidth: .infinity)
    } else {
      HStack(alignment: .top, spacing: 0) {
        ScrollView {
          Page(e: e, studying: true).padding(.horizontal, 34).padding(.vertical, 12)
        }.frame(maxWidth: .infinity)
        Divider()
        ScrollView {
          ReferencePane(word: e.word).padding(.horizontal, 28).padding(.vertical, 16)
        }.frame(maxWidth: .infinity)
      }.frame(maxWidth: 1360)
    }
  }
  private func shortcutLabel(_ action: ShortcutAction) -> some View {
    HStack(spacing: 9) {
      Text(action.title)
      if let key = s.shortcuts[action] {
        Text(key.displayName)
          .font(.system(size: 13, weight: .medium))
          .padding(.horizontal, 5).frame(minWidth: 23, minHeight: 21)
          .background(.foreground.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
          .accessibilityHidden(true)
      }
    }.lineLimit(1).minimumScaleFactor(0.78)
  }

  @ViewBuilder func actions(_ e: Entry) -> some View {
    if !shown {
      Button {
        perform(.reveal)
      } label: {
        shortcutLabel(.reveal).font(.system(size: 17, weight: .semibold)).frame(
          width: 214, height: 48)
      }.buttonStyle(PrimaryActionStyle()).help(s.shortcuts.help(.reveal, studying: true))
    } else {
      HStack(spacing: 12) {
        ForEach([ShortcutAction.missed, .known], id: \.self) { action in
          let description = answerDescription(action, entry: e)
          Button(action.title) { perform(action) }
            .buttonStyle(RecallButtonStyle(remembered: action == .known))
            .help(description)
            .accessibilityLabel(description)
        }
      }
    }
  }
  private func practiceSummary(_ round: NotebookPractice) -> some View {
    let missed = round.missed.count
    let known = round.cards.count - missed
    return VStack(spacing: 16) {
      Image(systemName: "checkmark.circle").font(.system(size: 48)).foregroundStyle(accent)
      Text(L("本轮练习完成", "Practice complete")).font(.largeTitle.bold())
      Text(L("记得 \(known) 个 · 忘了 \(missed) 个", "Remembered \(known) · Missed \(missed)"))
      Text(L("本次练习不改变个人星级和复习时间。", "Practice leaves ratings and review dates unchanged."))
        .foregroundStyle(.secondary)
      HStack {
        Button(L("返回单词本", "Back to Notebook")) { s.browse() }
        if missed > 0 {
          Button(L("重练忘记的词", "Retry missed words")) { s.continuePractice(repeatMisses: true) }
        }
        if round.remainingCount > 0 {
          Button(L("继续学习 · \(round.remainingCount)", "Continue · \(round.remainingCount)")) {
            s.continuePractice(repeatMisses: false)
          }.keyboardShortcut(.defaultAction)
        }
      }.controlSize(.large)
    }
  }

  var endView: some View {
    VStack(spacing: 18) {
      Image(systemName: "checkmark.circle.fill").font(.system(size: 52)).foregroundStyle(accent)
      Text(
        s.sessionCount == 0
          ? L("这组词暂时没有学习任务", "You're all caught up") : L("本轮完成", "Session complete")
      ).font(.largeTitle.bold())
      if s.sessionCount > 0 {
        Text(L("已更新 \(s.sessionCount) 个单词的复习时间", "Scheduled \(s.sessionCount) reviews"))
          .foregroundStyle(.secondary)
      }
      let pending = s.visible.filter { $0.card == nil || $0.due(s.now) }.count
      if pending == 0, let due = s.visible.compactMap({ $0.card?.due }).min() {
        Text(
          L("下次复习  ", "Next review  ")
            + due.formatted(.dateTime.year().month().day().hour().minute().locale(s.uiLocale))
        )
        .foregroundStyle(
          .secondary)
      }
      HStack {
        Button(L("资料库", "Library")) { s.browse() }
        if pending > 0 {
          Button(L("继续学习 · \(pending)", "Continue · \(pending)")) { s.start() }.keyboardShortcut(
            .defaultAction)
        }
      }.controlSize(.large)
    }
  }
}

struct BookOptions: View {
  @EnvironmentObject var s: Store
  var body: some View {
    Section(L("切换词书", "Switch Book")) {
      ForEach(s.books, id: \.self) { b in
        Button {
          s.openBook(b)
        } label: {
          if s.scope == .book(b) { Label(b, systemImage: "checkmark") } else { Text(b) }
        }
      }
    }
    if let b = s.scope?.book, let groups = s.groups[b] {
      Menu(L("按篇章学习", "Study a chapter")) {
        ForEach(groups, id: \.self) { g in Button(g) { s.openBook(b, group: g) } }
      }
    }
    Divider()
    Button(L("添加内置词书…", "Add a built-in book…")) { s.panel = .catalog }
    Button(L("导入自己的词书…", "Import a book…")) { s.choose() }
  }
}
