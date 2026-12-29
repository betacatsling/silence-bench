import SwiftUI

/// Both modes live in the same window and share one moving divider. Each side
/// lays out its text at the destination width, independent of the animation.
struct ReadingSplit<Words: View, Detail: View, TextPane: View, Inspector: View>: View {
  let reading: Bool
  let inspecting: Bool
  let sidebarHidden: Bool
  var wordOrigin: Bool?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.sidebarInset) private var inset
  @Environment(\.expandedSidebarWidth) private var expandedWidth
  @ViewBuilder let words: Words
  @ViewBuilder let detail: Detail
  @ViewBuilder let text: TextPane
  @ViewBuilder let inspector: Inspector

  // Keep the hidden documents mounted at the size they had when covered.
  // Resizing the window should only reflow the visible mode.
  @LocalState private var covered: CoveredColumns?

  @AppStorage("wordListWidth") private var listWidth = 400.0
  @AppStorage("wordListWidthWithoutSidebar") private var hiddenListWidth: Double?
  @GestureState private var drag: CGFloat = 0

  var body: some View {
    GeometryReader { geo in
      let width = max(0, geo.size.width - inset)
      // Clamp both endpoints before interpolating. Switching the minimum at
      // the start of the slide would instantly resize the list and its badges.
      let progress = expandedWidth > 0 ? inset / expandedWidth : 0
      let columns = SidebarColumns(window: geo.size.width, sidebar: expandedWidth)
      let range = sidebarHidden ? columns.hidden : columns.shown
      let middle = columns.listWidth(
        preferred: listWidth, whenHidden: hiddenListWidth ?? listWidth, drag: drag,
        progress: progress)
      // Tabs only replace content. Both modes share the handle, constraints,
      // and visibility. Hiding the right pane never writes a new preference.
      let split = inspecting ? middle : width
      let detailWidth = max(0, width - middle - 1)
      let layout = ColumnLayout(
        middle: middle, right: detailWidth,
        shownRight: sidebarHidden && hiddenListWidth == nil && drag == 0
          ? geo.size.width - expandedWidth - columns.shown.clamped(listWidth) - 1 : nil)
      let wordPosition = layout.wordPosition(
        width: detailWidth, reading: reading, wasReading: wordOrigin ?? covered?.reading)

      let current = CoveredColumns(
        reading: reading, height: geo.size.height, body: split, detail: detailWidth, layout: layout)
      let parked = covered.flatMap { $0.reading == reading ? $0 : nil } ?? current
      let page = reading ? parked : current
      let reader = reading ? current : parked
      // The article travels under the moving seam. Counter the shift in
      // both the mask and the artwork so their window coordinates stay fixed.
      let recess = reading ? 0 : min(52, split * 0.2)

      ZStack(alignment: .leading) {
        // The list's trailing edge and the detail divider move together.
        // Limit layout updates to the changing width inside that moving layer.
        PaneMotion(reading: false, destination: inset, revealFrom: 0, liftsEdge: true) {
          let canvas = geo.size.width
          PaneMotion(reading: false, inspecting: inspecting, destination: split) {
            words
              .environment(\.columnWidth, split)
              .modifier(
                ListMeasure(
                  width: split, leading: ReadingTabs.leadingInset(sidebarHidden: sidebarHidden))
              )
              // An opaque article covers this list. Install its final width
              // once instead of resizing hidden native rows on every frame.
              .animation(
                Motion.sidebar.animation(reduced: reduceMotion || reading), value: sidebarHidden
              )
              .animation(
                Motion.pane.animation(reduced: reduceMotion), value: inspecting
              )
              .frame(width: canvas, height: page.height, alignment: .trailing)
          }
          .frame(width: canvas, height: page.height)
          .offset(x: split - canvas)
          .frame(width: geo.size.width, alignment: .leading)
          .background { PanePaper(width: geo.size.width, x: inset, list: true) }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .offset(x: inset)
        .allowsHitTesting(!reading)
        .accessibilityHidden(reading)

        PaneMotion(
          reading: reading, destination: inset - recess,
          revealFrom: reading ? 0 : split + recess
        ) {
          text.environment(\.columnWidth, reader.body)
            .environment(\.readingColumn, inspecting)
            .environment(\.textColumnWidth, reader.layout.article)
            .frame(width: reader.body, height: reader.height)
            .frame(width: geo.size.width, alignment: .leading)
            .background { PanePaper(width: geo.size.width, x: inset - recess, reading: reading) }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .offset(x: inset - recess)
        .allowsHitTesting(reading)
        .accessibilityHidden(!reading)

        PaneMotion(
          reading: reading, inspecting: inspecting,
          destination: inset + split, liftsEdge: true
        ) {
          ZStack(alignment: .leading) {
            detail
              .environment(\.wordColumns, page.layout)
              .frame(width: page.detail, height: page.height)
              .paneVisible(!reading, interactive: inspecting)
            inspector
              .environment(\.wordColumns, reader.layout)
              .frame(width: reader.detail, height: reader.height)
              // Keep the outgoing inspector visible until its layer clears the window.
              .paneVisible(reading, interactive: inspecting)
          }
          .environment(\.wordTextPosition, wordPosition)
          .environment(\.columnWidth, detailWidth)
          .environment(\.readingColumn, reading)
          .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
          .background {
            PanePaper(
              width: geo.size.width, x: inset + split,
              reading: reading, inspecting: inspecting)
          }
          .overlay(alignment: .leading) {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
          }
        }
        .frame(width: geo.size.width, height: geo.size.height)
        .offset(x: inset + split)

        if inspecting {
          Color.clear.frame(width: 9)
            .contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($drag) { value, state, _ in state = value.translation.width }
                .onEnded { value in
                  resizeMiddle(by: value.translation.width, in: range)
                }
            )
            .onHover { inside in
              if inside { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
            }
            .accessibilityLabel(L("中栏宽度", "Middle column width"))
            .accessibilityAdjustableAction { direction in
              let delta = direction == .increment ? 12.0 : -12.0
              resizeMiddle(by: delta, in: range)
            }
            .offset(x: inset + split - 4)
            .transition(.identity)
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
      .clipped()
      .onChange(of: reading, initial: true) { covered = current }
    }
  }

  // The window buttons impose a different minimum when the sidebar is
  // hidden. Drag from the actual divider, and never write a temporary clamp
  // back to the other layout (or to a wider window after an ineffective drag).
  private func resizeMiddle(by delta: CGFloat, in range: ClosedRange<CGFloat>) {
    let preference = sidebarHidden ? hiddenListWidth ?? listWidth : listWidth
    let start = range.clamped(preference)
    let end = range.resized(preference, by: delta)
    guard start != end else { return }
    if sidebarHidden { hiddenListWidth = end } else { listWidth = end }
  }

  private struct CoveredColumns {
    let reading: Bool
    let height, body, detail: CGFloat
    let layout: ColumnLayout
  }
}

struct SidebarColumns {
  let shown: ClosedRange<CGFloat>
  let hidden: ClosedRange<CGFloat>
  // Leave space for the definition and editing controls. Use the wider
  // reader toolbar as the lower bound even when displaying vocabulary.
  static let minimumDetail: CGFloat = 295

  static func listRange(_ available: CGFloat, hidden: Bool) -> ClosedRange<CGFloat> {
    let minimum = ReadingTabs.minimumReaderWidth(sidebarHidden: hidden)
    return minimum...max(minimum, available - minimumDetail - 1)
  }

  init(window: CGFloat, sidebar: CGFloat) {
    shown = Self.listRange(window - sidebar, hidden: false)
    hidden = Self.listRange(window, hidden: true)
  }

  func listWidth(
    preferred: CGFloat, whenHidden: CGFloat? = nil, drag: CGFloat, progress: CGFloat
  ) -> CGFloat {
    let start = hidden.resized(whenHidden ?? preferred, by: drag)
    let end = shown.resized(preferred, by: drag)
    return start + (end - start) * progress
  }
}

extension ClosedRange where Bound == CGFloat {
  func resized(_ preferred: CGFloat, by delta: CGFloat) -> CGFloat {
    clamped(clamped(preferred) + delta)
  }

  func clamped(_ value: CGFloat) -> CGFloat {
    Swift.min(upperBound, Swift.max(lowerBound, value))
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
  var list = false
  var reading = false
  var inspecting = false
  @Environment(\.paperImage) private var paperImage
  @Environment(\.backgroundStrength) private var strength
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    if strength > 0, contrast != .increased, paperImage != nil {
      GeometryReader { size in
        PaneMotion(reading: reading, inspecting: inspecting, destination: -x) {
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

private struct ListMeasure: ViewModifier, Animatable {
  var width: CGFloat
  var leading: CGFloat

  nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { AnimatablePair(width, leading) }
    set {
      width = newValue.first
      leading = newValue.second
    }
  }

  func body(content: Content) -> some View {
    content.environment(\.listHeadingInset, leading)
      .frame(width: width)
      .transaction { $0.animation = nil }
  }
}
