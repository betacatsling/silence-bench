import SwiftUI

/// A sidebar toggle can change the available margins without changing where a
/// sentence wraps. Resizing the actual window or dragging the divider still
/// changes the reading measure.
struct ColumnLayout {
  let detail: CGFloat
  let article: CGFloat
  let definition: CGFloat

  static func inspector(width: CGFloat, sidebarHidden: Bool) -> CGFloat {
    let maxInspector = max(
      0, width - ReadingTabs.minimumReaderWidth(sidebarHidden: sidebarHidden) - 1)
    return min(465, max(310, width * 0.40), maxInspector)
  }

  init(window: CGFloat, sidebar: CGFloat, preferredList: CGFloat) {
    let available = max(0, window - sidebar)
    let minimum = ReadingTabs.minimumListWidth(sidebarHidden: false)
    let list = min(max(minimum, preferredList), max(minimum, min(380, available - 350)))
    let side = Self.inspector(width: available, sidebarHidden: false)
    detail = min(756, max(0, available - list - 1))
    article = min(778, max(0, available - side - 1))
    definition = side
  }
}

/// Offset the change in the centered text margin while the parent divider
/// moves. The viewport stays full width so the margins also accept scrolling.
struct TextColumn<Content: View>: View {
  @Environment(\.textColumnWidth) private var measure
  @Environment(\.sidebarInset) private var sidebar
  @Environment(\.readingColumn) private var reading
  @ViewBuilder let content: Content

  var body: some View {
    GeometryReader { geo in
      let width = min(measure ?? geo.size.width, geo.size.width)
      let left = ((geo.size.width - width) / 2).rounded(.down)
      PaneMotion(reading: reading, sidebarHidden: sidebar == 0, destination: left) {
        content.environment(\.textColumnWidth, width)
          .frame(width: geo.size.width, height: geo.size.height)
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
  }
}
