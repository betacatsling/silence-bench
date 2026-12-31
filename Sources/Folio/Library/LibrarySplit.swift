import SwiftUI

extension FocusedValues {
  @Entry var librarySidebarHidden: Binding<Bool>?
}

/// The native split supplies the draggable divider. The reader sits above its
/// detail area so every column moves in one coordinate space, the window.
struct LibrarySplit<Sidebar: View, Detail: View>: View {
  @Environment(\.fullWindowIllustration) private var fullWindowIllustration
  @Binding var hidden: Bool
  @Binding var width: CGFloat
  let active: Bool
  let fullScreen: Bool
  @ViewBuilder let sidebar: Sidebar
  @ViewBuilder let detail: Detail

  // Dragging the divider can also collapse the native column.
  @LocalState private var columns = NavigationSplitViewVisibility.all

  var body: some View {
    GeometryReader { geometry in
      NavigationSplitView(columnVisibility: $columns) {
        sidebar
          .environment(\.sidebarInset, hidden ? 0 : width)
          .background(alignment: .topLeading) {
            if fullWindowIllustration {
              // The sidebar is the leftmost slice of the same canvas as the reader.
              BenchPaper()
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
          }
          .ignoresSafeArea(.container, edges: .top)
          .toolbar(removing: .sidebarToggle)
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
      .frame(width: geometry.size.width, height: geometry.size.height)
      .allowsHitTesting(!hidden)
      .overlay(alignment: .leading) {
        detail
          .environment(\.sidebarInset, hidden ? 0 : width)
          .environment(\.expandedSidebarWidth, width)
          .environment(\.listHeadingInset, ReadingTabs.leadingInset(sidebarHidden: hidden))
      }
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
        .padding(.leading, fullScreen ? StudyCover.inset : ControlMetrics.windowInset)
        .frame(height: ControlMetrics.barHeight)
    }
    .focusedSceneValue(\.librarySidebarHidden, active ? $hidden : nil)
  }
}
