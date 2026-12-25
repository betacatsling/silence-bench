import SwiftUI

/// Both modes live in the same window and share one moving divider. Each side
/// lays out its text at the destination width, independent of the animation.
struct ReadingSplit<Words: View, Detail: View, TextPane: View, Inspector: View>: View {
  let reading: Bool
  let inspecting: Bool
  let sidebarHidden: Bool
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
      // Reserve the traffic lights, sidebar toggle, two tabs and search in one row.
      let minimum = ReadingTabs.minimumListWidth(sidebarHidden: sidebarHidden)
      let range = minimum...max(minimum, min(380, width - 350))
      let base = min(range.upperBound, max(range.lowerBound, listWidth))
      let list = min(range.upperBound, max(range.lowerBound, base + drag))
      // The search and reading tools may still be moving in from the old,
      // wider column. Keep room for their layers until the divider covers them.
      let listCanvas = max(list, ReadingTabs.minimumListWidth(sidebarHidden: true))
      let side = ColumnLayout.inspector(width: width, sidebarHidden: sidebarHidden)
      let layout = ColumnLayout(
        window: geo.size.width, sidebar: expandedWidth,
        preferredList: listWidth + drag)
      let bodyWidth = inspecting ? max(0, width - side - 1) : width
      let split = reading ? bodyWidth : list

      ZStack(alignment: .leading) {
        PaneMotion(reading: false, sidebarHidden: sidebarHidden, destination: inset) {
          words.environment(\.columnWidth, list)
            .frame(width: list, height: geo.size.height)
            .frame(width: listCanvas, alignment: .leading)
            .background {
              PanePaper(width: geo.size.width, x: inset, hidden: sidebarHidden, list: true)
            }
        }
        .frame(width: listCanvas, height: geo.size.height)
        .offset(x: inset)
        .allowsHitTesting(!reading)
        .accessibilityHidden(reading)

        PaneMotion(
          reading: reading, sidebarHidden: sidebarHidden, destination: inset,
          revealFrom: reading ? 0 : list
        ) {
          text.environment(\.columnWidth, bodyWidth)
            .environment(\.readingColumn, inspecting)
            .environment(\.textColumnWidth, layout.article)
            .frame(width: bodyWidth, height: geo.size.height)
            .frame(width: geo.size.width, alignment: .leading)
            .background { PanePaper(width: geo.size.width, x: inset, hidden: sidebarHidden) }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .offset(x: inset)
        .allowsHitTesting(reading)
        .accessibilityHidden(!reading)

        PaneMotion(
          reading: reading, inspecting: reading && inspecting, sidebarHidden: sidebarHidden,
          destination: inset + split
        ) {
          ZStack(alignment: .leading) {
            detail
              .environment(\.textColumnWidth, layout.detail)
              .frame(width: max(0, width - list - 1), height: geo.size.height)
              .paneVisible(!reading)
            inspector
              .environment(\.textColumnWidth, layout.definition)
              .frame(width: side, height: geo.size.height)
              // Keep the outgoing inspector visible until its layer clears the window.
              .paneVisible(reading, interactive: inspecting)
          }
          .environment(\.columnWidth, max(0, width - split - 1))
          .environment(\.readingColumn, reading)
          .frame(width: width, height: geo.size.height, alignment: .leading)
          .background {
            PanePaper(
              width: geo.size.width, x: inset + split, hidden: sidebarHidden,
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
                  listWidth = min(
                    range.upperBound, max(range.lowerBound, base + value.translation.width))
                }
            )
            .onHover { inside in
              if inside { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
            }
            .accessibilityLabel(L("词汇栏宽度", "Word list width"))
            .accessibilityAdjustableAction { direction in
              let delta = direction == .increment ? 12.0 : -12.0
              listWidth = min(range.upperBound, max(range.lowerBound, base + delta))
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
  let hidden: Bool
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
        PaneMotion(reading: reading, inspecting: inspecting, sidebarHidden: hidden, destination: -x)
        {
          BenchPaper(list: list)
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
