import SwiftUI

/// Both modes live in the same window and share one moving divider. Each side
/// lays out its text at the destination width, independent of the animation.
struct ReadingSplit<Words: View, Detail: View, TextPane: View, Inspector: View>: View {
  let reading: Bool
  let inspecting: Bool
  let sidebarHidden: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.sidebarInset) private var inset
  @Environment(\.expandedSidebarWidth) private var expandedWidth
  @ViewBuilder let words: Words
  @ViewBuilder let detail: Detail
  @ViewBuilder let text: TextPane
  @ViewBuilder let inspector: Inspector

  @AppStorage("wordListWidth") private var listWidth = 246.0
  @GestureState private var drag: CGFloat = 0

  var body: some View {
    GeometryReader { geo in
      let width = max(0, geo.size.width - inset)
      // Clamp both endpoints before interpolating. Switching the minimum at
      // the start of the slide would instantly resize the list and its badges.
      let progress = expandedWidth > 0 ? inset / expandedWidth : 0
      let columns = SidebarColumns(window: geo.size.width, sidebar: expandedWidth)
      let range = sidebarHidden ? columns.hidden : columns.shown
      let base = range.clamped(listWidth)
      let list = columns.listWidth(preferred: listWidth, drag: drag, progress: progress)
      let side = columns.inspectorWidth(progress: progress)
      let layout = ColumnLayout(
        window: geo.size.width, sidebar: expandedWidth,
        preferredList: listWidth + drag)
      let bodyWidth = inspecting ? max(0, width - side - 1) : width
      let split = reading ? bodyWidth : list
      let detailWidth = max(0, width - list - 1)
      let gap = layout.wordInsetDifference(detailWidth: detailWidth, inspectorWidth: side)

      ZStack(alignment: .leading) {
        words
          .frame(width: list, height: geo.size.height)
          .background {
            PanePaper(width: geo.size.width, x: inset, list: true)
          }
          .offset(x: inset)
          .allowsHitTesting(!reading)
          .accessibilityHidden(reading)

        PaneMotion(
          reading: reading, destination: inset,
          revealFrom: reading ? 0 : list
        ) {
          text.environment(\.columnWidth, bodyWidth)
            .environment(\.readingColumn, inspecting)
            .environment(\.textColumnWidth, layout.article)
            .frame(width: bodyWidth, height: geo.size.height)
            .frame(width: geo.size.width, alignment: .leading)
            .background { PanePaper(width: geo.size.width, x: inset) }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .offset(x: inset)
        .allowsHitTesting(reading)
        .accessibilityHidden(!reading)

        PaneMotion(
          reading: reading, inspecting: reading && inspecting,
          destination: inset + split
        ) {
          ZStack(alignment: .leading) {
            detail
              .frame(width: detailWidth, height: geo.size.height)
              .paneVisible(!reading)
            inspector
              .frame(width: side, height: geo.size.height)
              // Keep the outgoing inspector visible until its layer clears the window.
              .paneVisible(reading, interactive: inspecting)
          }
          // Both documents stay mounted after returning from an article.
          // Publish one layout so each document always uses its own measure.
          .environment(\.wordColumns, layout)
          .modifier(WordTextPosition(inset: reading ? 0 : gap))
          .animation(Motion.pane.animation(reduced: reduceMotion), value: reading)
          .environment(\.columnWidth, max(0, width - split - 1))
          .environment(\.readingColumn, reading)
          .frame(width: width, height: geo.size.height, alignment: .leading)
          .background {
            PanePaper(
              width: geo.size.width, x: inset + split,
              reading: reading, inspecting: reading && inspecting)
          }
          .overlay(alignment: .leading) {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
          }
        }
        .frame(width: width, height: geo.size.height)
        .offset(x: inset + split)

        if !reading {
          Color.clear.frame(width: 9)
            .contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($drag) { value, state, _ in state = value.translation.width }
                .onEnded { value in
                  listWidth = range.clamped(base + value.translation.width)
                }
            )
            .onHover { inside in
              if inside { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
            }
            .accessibilityLabel(L("词汇栏宽度", "Word list width"))
            .accessibilityAdjustableAction { direction in
              let delta = direction == .increment ? 12.0 : -12.0
              listWidth = range.clamped(base + delta)
            }
            .offset(x: inset + split - 4)
            .transition(.identity)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
      .clipped()
    }
  }
}

struct SidebarColumns {
  let shown: ClosedRange<CGFloat>
  let hidden: ClosedRange<CGFloat>
  private let shownInspector: CGFloat
  private let hiddenInspector: CGFloat

  init(window: CGFloat, sidebar: CGFloat) {
    func range(_ available: CGFloat, hidden: Bool) -> ClosedRange<CGFloat> {
      let minimum = ReadingTabs.minimumListWidth(sidebarHidden: hidden)
      return minimum...max(minimum, min(380, available - 350))
    }
    shown = range(window - sidebar, hidden: false)
    hidden = range(window, hidden: true)
    shownInspector = ColumnLayout.inspector(width: window - sidebar, sidebarHidden: false)
    hiddenInspector = ColumnLayout.inspector(width: window, sidebarHidden: true)
  }

  func listWidth(preferred: CGFloat, drag: CGFloat, progress: CGFloat) -> CGFloat {
    let start = hidden.clamped(hidden.clamped(preferred) + drag)
    let end = shown.clamped(shown.clamped(preferred) + drag)
    return start + (end - start) * progress
  }

  func inspectorWidth(progress: CGFloat) -> CGFloat {
    hiddenInspector + (shownInspector - hiddenInspector) * progress
  }
}

extension ClosedRange where Bound == CGFloat {
  fileprivate func clamped(_ value: CGFloat) -> CGFloat {
    Swift.min(upperBound, Swift.max(lowerBound, value))
  }
}

extension EnvironmentValues {
  @Entry var listHeadingInset: CGFloat = ControlMetrics.inset
}

extension View {
  fileprivate func paneVisible(_ active: Bool, interactive: Bool = true) -> some View {
    opacity(active ? 1 : 0)
      .allowsHitTesting(active && interactive)
      .accessibilityHidden(!active || !interactive)
      .transition(.identity)
      .transaction { $0.animation = nil }
  }
}

/// Keep artwork in window coordinates, including while reversing a slide.
/// Each opaque panel clips its own copy, so outgoing text cannot bleed through.
private struct PanePaper: View {
  let width: CGFloat
  let x: CGFloat
  var list = false
  var reading = false
  var inspecting = false
  @Environment(\.benchTheme) private var theme
  @Environment(\.customBackdrop) private var custom
  @Environment(\.backgroundStrength) private var strength
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    if strength > 0, contrast != .increased, custom != nil || theme.artwork != nil {
      GeometryReader { size in
        Group {
          if list {
            BenchPaper(list: true)
          } else {
            PaneMotion(reading: reading, inspecting: inspecting, destination: -x) {
              BenchPaper(list: false)
            }
          }
        }
        .frame(width: width, height: size.size.height)
        .offset(x: -x)
      }
      .clipped().allowsHitTesting(false).accessibilityHidden(true)
    } else {
      BenchPaper(list: list)
    }
  }
}
