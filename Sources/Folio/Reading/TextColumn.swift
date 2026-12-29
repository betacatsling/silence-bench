import SwiftUI

/// A sidebar toggle can change the available margins without changing where a
/// sentence wraps. Resizing the actual window or dragging the divider still
/// changes the reading measure.
struct ColumnLayout: Equatable {
  let detail: CGFloat
  let article: CGFloat
  let definition: CGFloat

  static let detailPadding: CGFloat = 38
  static let inspectorPadding: CGFloat = 26

  func wordPosition(
    detailWidth: CGFloat, inspectorWidth: CGFloat, reading: Bool, wasReading: Bool?
  ) -> WordTextPosition {
    let page = max(0, detailWidth - detail) / 2 + Self.detailPadding
    let lookup = max(0, inspectorWidth - definition) / 2 + Self.inspectorPadding
    return WordTextPosition(
      destination: reading ? lookup : page,
      initial: wasReading.map { $0 ? lookup : page })
  }

  static func inspector(width: CGFloat, sidebarHidden: Bool) -> CGFloat {
    let maxInspector = max(
      0, width - ReadingTabs.minimumReaderWidth(sidebarHidden: sidebarHidden) - 1)
    return min(465, max(310, width * 0.40), maxInspector)
  }

  init(window: CGFloat, sidebar: CGFloat, preferredList: CGFloat) {
    let available = max(0, window - sidebar)
    let list = SidebarColumns.listRange(available, hidden: false).clamped(preferredList)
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
  @Environment(\.readingColumn) private var reading
  @Environment(\.wordTextPosition) private var word
  var entrance: WordEntrance?
  @ViewBuilder let content: Content

  var body: some View {
    GeometryReader { geo in
      let width = min(measure ?? geo.size.width, geo.size.width)
      let left = ((geo.size.width - width) / 2).rounded(.down)
      PaneMotion(
        reading: reading, destination: word?.destination ?? left, initial: word?.initial,
        entrance: entrance
      ) {
        content.environment(\.textColumnWidth, width)
          .frame(width: geo.size.width, height: geo.size.height)
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
  }
}

extension EnvironmentValues {
  @Entry var wordColumns: ColumnLayout?
  @Entry var wordTextPosition: WordTextPosition?
}

/// Both documents use the visible column's margin as their motion target.
/// Even a newly mounted word starts from the previous mode's margin.
struct WordTextPosition: Equatable {
  let destination: CGFloat
  let initial: CGFloat?
}
