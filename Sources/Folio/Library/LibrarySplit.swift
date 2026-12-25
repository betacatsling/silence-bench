import SwiftUI

extension FocusedValues {
  @Entry var librarySidebarHidden: Binding<Bool>?
}

/// The native split supplies the draggable divider. The reader sits above its
/// detail area so every column moves in one coordinate space, the window.
struct LibrarySplit<Sidebar: View, Detail: View>: View {
  @Binding var hidden: Bool
  @ViewBuilder let sidebar: Sidebar
  @ViewBuilder let detail: Detail
  @LocalState private var width: CGFloat = 222

  // Dragging the system divider all the way left collapses the native column
  // itself. In that case there is no additional distance to translate.
  @LocalState private var columns = NavigationSplitViewVisibility.all

  var body: some View {
    GeometryReader { geometry in
      let shift = hidden && columns == .all ? width : 0
      NavigationSplitView(columnVisibility: $columns) {
        sidebar
          .toolbar(removing: .sidebarToggle)
          .background(SidebarMotion(shift: shift))
          .onGeometryChange(for: CGFloat.self) {
            $0.size.width
          } action: { size in
            if size > 0 { width = size }
          }
          .allowsHitTesting(!hidden)
          .accessibilityHidden(hidden)
          .frame(minWidth: 204, idealWidth: 222, maxWidth: 350)
          .navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 350)
      } detail: {
        Color(nsColor: .textBackgroundColor)
      }
      .frame(width: geometry.size.width + shift, height: geometry.size.height)
      .offset(x: -shift)
      detail
        .environment(\.sidebarInset, hidden ? 0 : width)
        .environment(\.expandedSidebarWidth, width)
    }
    .onChange(of: columns) {
      hidden = columns == .detailOnly || columns == .doubleColumn
    }
    .onChange(of: hidden) {
      if !hidden { columns = .all }
    }
    .background(Color(nsColor: .textBackgroundColor))
    .overlay(alignment: .topLeading) {
      SidebarToggle(hidden: $hidden)
        .padding(.leading, ControlMetrics.windowInset)
        .frame(height: ControlMetrics.barHeight)
    }
    .focusedSceneValue(\.librarySidebarHidden, $hidden)
  }
}

private struct SidebarMotion: NSViewRepresentable {
  let shift: CGFloat

  func makeNSView(context: Context) -> Marker { Marker() }

  func updateNSView(_ marker: Marker, context: Context) {
    let previous = marker.shift
    marker.shift = shift
    guard previous != shift else { return }
    var ancestor = marker.superview
    while let view = ancestor, !(view is NSSplitView) { ancestor = view.superview }
    guard let layer = ancestor?.layer else { return }
    Motion.pane.slide(
      layer, from: -previous, to: -shift, on: marker.window?.screen,
      animated: !context.environment.accessibilityReduceMotion)
  }

  final class Marker: NSView {
    var shift: CGFloat = 0
  }
}
