import SwiftUI

extension FocusedValues {
  @Entry var librarySidebarHidden: Binding<Bool>?
}

/// Keep the native split and its draggable divider. Extending the split off
/// the leading edge lets the entire column move without resizing text per frame.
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
          .background(SidebarMotion(shift: shift))
          .navigationSplitViewColumnWidth(min: 204, ideal: 222, max: 350)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.width
          } action: { size in
            if size > 0 { width = size }
          }
          .allowsHitTesting(!hidden)
          .accessibilityHidden(hidden)
      } detail: {
        detail
      }
      .frame(width: geometry.size.width + shift, height: geometry.size.height)
      .offset(x: -shift)
    }
    .onChange(of: columns) {
      hidden = columns == .detailOnly || columns == .doubleColumn
    }
    .onChange(of: hidden) {
      if !hidden { columns = .all }
    }
    .background(Color(nsColor: .textBackgroundColor))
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
