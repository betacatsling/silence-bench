import SwiftUI

/// Folding changes how the selection looks, never the actual chapter, search or reading position.
struct SidebarDisclosure {
  private(set) var expandedBook: String?

  mutating func update(from previous: Scope?, to current: Scope?) {
    // SwiftUI supplies the same value twice on first appearance. Restore chapters visibly
    // but wait for an explicit click before showing a restored book's study counts.
    if case .group(let book, _) = current {
      expandedBook = book
    } else if previous != current {
      expandedBook = current?.book
    }
  }

  func selection(for scope: Scope?) -> Scope? {
    if let book = scope?.book, expandedBook != book { return .book(book) }
    return scope
  }

  /// Return a navigation target only if the user switched books.
  mutating func toggle(_ book: String, in scope: Scope?) -> Scope? {
    guard scope?.book == book else { return .book(book) }
    expandedBook = expandedBook == book ? nil : book
    return nil
  }
}

struct LibrarySidebar: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.sidebarInset) private var inset
  @Environment(\.bookTint) private var bookTint
  @Environment(\.benchTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @Environment(\.fullWindowIllustration) private var fullWindowIllustration
  @Binding var disclosure: SidebarDisclosure
  let searching: Bool
  @EnvironmentObject private var store: Store

  var body: some View {
    // The library recedes a fraction of the distance travelled by the page.
    let x = inset == 0 ? -42.0 : 0
    PaneMotion(reading: false, destination: 0, fadesSidebar: true) {
      VStack(spacing: 0) {
        ControlBar(avoidsWindowButtons: true) { Spacer(minLength: 0) }
        StudyButton(store: store) { title in
          Label(title, systemImage: "play.fill")
            .font(.headline).frame(maxWidth: .infinity, minHeight: StudyCover.height)
        }
        .buttonStyle(ActionStyle())
        .padding(.horizontal, StudyCover.inset).padding(.bottom, 10)

        // Only the middle list scrolls. Clip it so it cannot draw over the controls in full screen.
        VStack(spacing: 0) {
          sources.frame(maxHeight: .infinity).clipped()
          sidebarTools
        }
        .offset(x: x)
        .animation(Motion.sidebar.animation(reduced: reduced), value: inset == 0)
      }
    }
    .background {
      if theme != .classic { bookTint.opacity(0.055) }
    }
  }

  private var selection: Binding<Scope?> {
    Binding(
      get: { disclosure.selection(for: store.scope) },
      set: { target in
        guard let target, target != disclosure.selection(for: store.scope) else { return }
        store.selectLibraryScope(target)
      })
  }

  private var sources: some View {
    List(selection: selection) {
      Section(L("浏览", "Browse")) {
        row(.all, "square.stack.3d.up.fill", .blue)
        row(.due, "clock.arrow.circlepath", .green)
        row(.notebook, "star.fill", .orange)
      }
      Section(L("我的词书", "My Books")) {
        ForEach(store.books, id: \.self) { book in
          bookRow(book).contextMenu {
            Button(L("阅读文章", "Read articles")) { store.showReader(book) }
            Button(L("导入文章…", "Import articles…")) { store.chooseArticles(book) }
            Button(L("学习这本词书", "Study This Book")) { store.openBook(book) }
            Button(L("重命名词书…", "Rename Book…")) { store.panel = .rename(book) }
              .disabled(store.importingBook)
            Divider()
            Button(L("移除词书…", "Remove Book…"), role: .destructive) {
              store.pendingRemoval = .book(book)
            }
          }
          if disclosure.expandedBook == book, store.scope.book == book,
            let groups = store.groups[book]
          {
            ForEach(groups, id: \.self) { group in
              HStack(spacing: 8) {
                Image(systemName: "text.alignleft").font(.caption).foregroundStyle(.secondary)
                Text(group.replacingOccurrences(of: "　", with: " ")).lineLimit(1)
              }.padding(.leading, 10).tag(Scope.group(book, group)).help(group)
            }
          }
          // Keep disclosure metadata in the sidebar, below the chapters. It
          // must not change the first row of either the chapter or word list.
          if !searching, disclosure.expandedBook == book, let counts = store.openBookCounts(book) {
            Text(counts.summary)
              .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
              .lineLimit(1).minimumScaleFactor(0.85).padding(.leading, 8)
              .help(counts.summary)
          }
        }
      }
    }.listStyle(.sidebar)
      .animation(Motion.Response.disclosure.animation(reduced: reduced), value: disclosure.expandedBook)
  }

  private func row(_ scope: Scope, _ symbol: String, _ color: Color) -> some View {
    Label {
      Text(scope.title).lineLimit(1)
    } icon: {
      Image(systemName: symbol).foregroundStyle(color)
    }
    .badge(store.count(scope)).tag(scope).help(scope.title)
  }

  @ViewBuilder private func bookRow(_ book: String) -> some View {
    let scope = Scope.book(book)
    let hasGroups = store.groups[book]?.isEmpty == false
    if hasGroups || (store.scope == scope && store.reading == nil) {
      SidebarBookRow(
        book: book, count: store.count(scope), hasGroups: hasGroups,
        expanded: disclosure.expandedBook == book, selected: selection.wrappedValue == scope
      ) {
        if let target = disclosure.toggle(book, in: store.scope) {
          store.selectLibraryScope(target)
        }
      }.tag(scope)
    } else {
      row(scope, "book.closed.fill", bookTint)
    }
  }

  private var sidebarTools: some View {
    VStack(alignment: .leading, spacing: 0) {
      Divider().padding(.horizontal, 8).padding(.bottom, 6)
      Button {
        store.panel = .catalog
      } label: {
        Label(L("内置词书", "Built-in Books"), systemImage: "books.vertical")
      }.help(ShortcutAction.catalog.title)
      Button {
        store.choose()
      } label: {
        Label(
          store.importingBook ? L("正在读取…", "Reading…") : L("导入词书…", "Import Book…"),
          systemImage: "square.and.arrow.down")
      }.help(ShortcutAction.importBook.title).disabled(store.importingBook)
      Button {
        store.addDictionary()
      } label: {
        Label(
          store.indexing ? L("正在导入…", "Importing…") : L("导入词典…", "Import Dictionary…"),
          systemImage: "character.book.closed")
      }.disabled(store.indexing)
      SidebarSettings()
    }
    .labelStyle(SidebarToolLabelStyle())
    .buttonStyle(ToolActionStyle())
    .padding(.horizontal, 10).padding(.bottom, 10)
    .background {
      if fullWindowIllustration {
        let paper = theme.paper(scheme)
        LinearGradient(
          colors: [.clear, paper.opacity(0.52), paper.opacity(0.68)],
          startPoint: .top, endPoint: .bottom)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

private struct SidebarToolLabelStyle: LabelStyle {
  @Environment(\.colorSchemeContrast) private var contrast

  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 8) {
      configuration.icon.frame(width: 18)
      configuration.title
    }
    .font(.callout)
    .foregroundStyle(Color.primary.opacity(contrast == .increased ? 1 : 0.76))
    .padding(.horizontal, 10)
    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
  }
}

private struct SidebarBookRow: View {
  @Environment(\.bookTint) private var bookTint
  @Environment(\.accessibilityReduceMotion) private var reduced
  let book: String
  let count: Int
  let hasGroups: Bool
  let expanded: Bool
  let selected: Bool
  let toggle: () -> Void

  var body: some View {
    let action =
      hasGroups
      ? (expanded ? L("收起分组", "Collapse chapters") : L("展开分组", "Expand chapters"))
      : (expanded ? L("隐藏学习情况", "Hide study counts") : L("查看学习情况", "Show study counts"))

    HStack(spacing: 4) {
      if selected {
        Button(action: toggle) {
          HStack(spacing: 4) {
            label
            Spacer(minLength: 0)
            disclosure
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(book + " · " + action)
      } else {
        label
        Spacer(minLength: 0)
        Button(action: toggle) { disclosure }.buttonStyle(.plain).accessibilityLabel(action)
      }
    }.help(book + " · " + action)
  }

  private var label: some View {
    Label {
      Text(book).lineLimit(1)
    } icon: {
      Image(systemName: "book.closed.fill").foregroundStyle(bookTint)
    }
  }

  private var disclosure: some View {
    HStack(spacing: 5) {
      Text(count, format: .number).font(.caption).monospacedDigit()
      if hasGroups {
        Image(systemName: "chevron.right")
          .font(.system(size: 10, weight: .semibold)).frame(width: 12, height: 22)
          .rotationEffect(.degrees(expanded ? 90 : 0))
          .animation(Motion.Response.disclosure.animation(reduced: reduced), value: expanded)
      }
    }.foregroundStyle(.secondary).contentShape(Rectangle())
  }
}

struct SidebarToggle: View {
  @EnvironmentObject private var updates: UpdateController
  @Environment(\.benchAccent) private var accent
  @Binding var hidden: Bool

  var body: some View {
    let title = hidden ? L("显示边栏", "Show Sidebar") : L("隐藏边栏", "Hide Sidebar")
    let showBadge = hidden && updates.phase.actionable
    let help = showBadge ? "\(title) · \(updates.phase.title)" : title
    IconAction(symbol: "sidebar.left", title: help) {
      hidden.toggle()
    }.controlSurface()
      .overlay(alignment: .topTrailing) {
        if showBadge {
          Circle().fill(accent).frame(width: 8, height: 8)
            .padding(2).allowsHitTesting(false).accessibilityHidden(true)
        }
      }
  }
}
