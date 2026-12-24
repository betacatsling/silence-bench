import SwiftUI

/// Both modes live in the same window and share one moving divider. Each side
/// lays out its text at the destination width, independent of the animation.
struct ReadingSplit<Words: View, Detail: View, TextPane: View, Inspector: View>: View {
  let reading: Bool
  let inspecting: Bool
  @ViewBuilder let words: Words
  @ViewBuilder let detail: Detail
  @ViewBuilder let text: TextPane
  @ViewBuilder let inspector: Inspector

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("wordListWidth") private var listWidth = 246.0
  @GestureState private var drag: CGFloat = 0

  var body: some View {
    let motion: Animation? = reduceMotion ? nil : .easeInOut(duration: 0.30)
    GeometryReader { geo in
      let width = geo.size.width
      let range = 198.0...max(198, min(380, width - 350))
      let base = min(range.upperBound, max(range.lowerBound, listWidth))
      let list = min(range.upperBound, max(range.lowerBound, base + drag))
      let side = min(465, max(310, width * 0.40))
      let bodyWidth = inspecting ? max(0, width - side - 1) : width
      let split = reading ? bodyWidth : list
      let paper = Color(nsColor: .textBackgroundColor)

      ZStack(alignment: .leading) {
        text
          .frame(width: bodyWidth, height: geo.size.height)
          .clipped()
          .allowsHitTesting(reading)
          .accessibilityHidden(!reading)

        words
          .frame(width: list, height: geo.size.height)
          .background(Color(nsColor: .windowBackgroundColor))
          .clipped()
          .allowsHitTesting(!reading)
          .accessibilityHidden(reading)
          .offset(x: reading ? -list : 0)
          .animation(motion, value: reading)

        // Retain both text layouts during a reversal. Only the column's
        // position animates. Neither the controls nor the text cross-fade.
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
            .background(paper).offset(x: -1)
        }
        .geometryGroup()
        .offset(x: split + 1)
        .animation(motion, value: reading)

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
