import SwiftUI

extension FocusedValues {
  @Entry var librarySidebarHidden: Binding<Bool>?
}

private extension EnvironmentValues {
  @Entry var sidebarReveal: CGFloat = 1
}

// Observe progress outside LibrarySidebar.body so the list and its row
// counts do not need rebuilding on every frame. Leave the tint underneath.
struct SidebarFade: ViewModifier {
  @Environment(\.sidebarReveal) private var reveal

  func body(content: Content) -> some View {
    content.opacity(reveal)
  }
}

/// The native split supplies the draggable divider. The reader sits above its
/// detail area so every column moves in one coordinate space, the window.
struct LibrarySplit<Sidebar: View, Detail: View>: View {
  @Binding var hidden: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ViewBuilder let sidebar: Sidebar
  @ViewBuilder let detail: Detail
  @LocalState private var width: CGFloat = 222

  // Dragging the divider can also collapse the native column.
  @LocalState private var columns = NavigationSplitViewVisibility.all

  var body: some View {
    GeometryReader { geometry in
      NavigationSplitView(columnVisibility: $columns) {
        sidebar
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
      .modifier(SidebarLayout(width: width, reveal: hidden ? 0 : 1, detail: detail))
      .animation(Motion.sidebar.animation(reduced: reduceMotion), value: hidden)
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

private struct SidebarLayout<Detail: View>: ViewModifier, Animatable {
  let width: CGFloat
  var reveal: CGFloat
  let detail: Detail

  nonisolated var animatableData: CGFloat {
    get { reveal }
    set { reveal = newValue }
  }

  func body(content: Content) -> some View {
    let progress = min(1, max(0, reveal))
    let headingTravel = ReadingTabs.leadingInset(sidebarHidden: true) - ControlMetrics.inset
    ZStack(alignment: .leading) {
      // Keep the native list at full width. The opaque reader covers it from
      // the right, using the same progress as the stationary labels and icons.
      content
        .environment(\.sidebarReveal, progress)
        .allowsHitTesting(progress == 1)
      detail
        .environment(\.sidebarInset, width * progress)
        .environment(\.expandedSidebarWidth, width)
        .environment(\.listHeadingInset, ControlMetrics.inset + (1 - progress) * headingTravel)
    }
    .transaction { $0.animation = nil }
  }
}
