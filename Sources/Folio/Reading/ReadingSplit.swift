import SwiftUI

/// Both modes live in the same window and share one moving divider. Each side
/// lays out its text at the destination width, independent of the animation.
struct ReadingSplit<Words: View, Detail: View, TextPane: View, Inspector: View>: View {
  let reading: Bool
  let inspecting: Bool
  let sidebarHidden: Bool
  @ViewBuilder let words: Words
  @ViewBuilder let detail: Detail
  @ViewBuilder let text: TextPane
  @ViewBuilder let inspector: Inspector

  @AppStorage("wordListWidth") private var listWidth = 246.0
  @GestureState private var drag: CGFloat = 0

  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      // Reserve the traffic lights, sidebar toggle, two tabs and search in one row.
      let minimum = ReadingTabs.minimumListWidth(sidebarHidden: sidebarHidden)
      let range = minimum...max(minimum, min(380, width - 350))
      let base = min(range.upperBound, max(range.lowerBound, listWidth))
      let list = min(range.upperBound, max(range.lowerBound, base + drag))
      let maxInspector = max(
        0, width - ReadingTabs.minimumReaderWidth(sidebarHidden: sidebarHidden) - 1)
      let side = min(465, max(310, width * 0.40), maxInspector)
      let bodyWidth = inspecting ? max(0, width - side - 1) : width
      let split = reading ? bodyWidth : list
      let paper = Color(nsColor: .textBackgroundColor)

      ZStack(alignment: .leading) {
        // Keep the native list and search field in the window's responder chain.
        words
          .frame(width: list, height: geo.size.height)
          .background(Color(nsColor: .windowBackgroundColor))
          .allowsHitTesting(!reading)
          .accessibilityHidden(reading)

        PaneMotion(effect: .reveal, reading: reading, destination: reading ? 0 : list) {
          text
            .frame(width: bodyWidth, height: geo.size.height)
            .background(paper)
        }
        .frame(width: bodyWidth, height: geo.size.height)
        .allowsHitTesting(reading)
        .accessibilityHidden(!reading)

        PaneMotion(effect: .translate, reading: reading, destination: split) {
          ZStack(alignment: .leading) {
            detail
              .frame(width: max(0, width - list - 1), height: geo.size.height)
              .paneVisible(!reading)
            inspector
              .frame(width: side, height: geo.size.height)
              .paneVisible(reading && inspecting)
          }
          .frame(width: width, height: geo.size.height, alignment: .leading)
          .background(paper)
          .overlay(alignment: .leading) {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
              .background(paper)
          }
        }
        .frame(width: width, height: geo.size.height)
        .offset(x: split)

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
            .offset(x: split - 4)
            .transition(.identity)
        }
      }
      .frame(width: width, height: geo.size.height, alignment: .leading)
      .clipped()
      .background(paper)
    }
  }
}

extension View {
  fileprivate func paneVisible(_ active: Bool) -> some View {
    clipped()
      .opacity(active ? 1 : 0)
      .allowsHitTesting(active)
      .accessibilityHidden(!active)
      .transition(.identity)
      .transaction { $0.animation = nil }
  }
}
