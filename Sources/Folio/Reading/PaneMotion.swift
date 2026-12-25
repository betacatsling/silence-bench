import AppKit
import SwiftUI

/// SwiftUI lays out both panes at their final sizes. Core Animation interpolates
/// only a clip or a translation, without calling SwiftUI on each display refresh.
struct PaneMotion<Content: View>: NSViewRepresentable {
  let reading: Bool
  var inspecting = false
  let destination: CGFloat
  var initial: CGFloat? = nil
  var revealFrom: CGFloat? = nil
  var fadesSidebar = false
  @ViewBuilder var content: Content

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
    if proposal.width == nil { return nsView.root.fittingSize }
    return proposal.replacingUnspecifiedDimensions()
  }

  // The window can apply its preferred scheme after the first layout.
  // Observe it explicitly so a stationary pane does not keep the launch
  // appearance until the next sidebar toggle or window resize.
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.sidebarInset) private var sidebarInset

  private func rootView(_ context: Context) -> Root {
    var values = context.environment
    values.colorScheme = colorScheme
    return Root(content: content, values: values)
  }

  func makeNSView(context: Context) -> Host {
    Host(content: rootView(context), reveal: revealFrom != nil)
  }

  func updateNSView(_ host: Host, context: Context) {
    host.root.rootView = rootView(context)
    host.update(
      reading: reading, inspecting: inspecting,
      destination: destination,
      revealFrom: revealFrom,
      reduceMotion: context.environment.accessibilityReduceMotion,
      sidebarHidden: sidebarInset == 0, fadesSidebar: fadesSidebar, initial: initial)
  }

  struct Root: View {
    let content: Content
    let values: EnvironmentValues
    var body: some View { content.environment(\.self, values) }
  }

  final class Host: NSView {
    let root: NSHostingView<Root>
    private let maskLayer: CALayer?
    private var last: (reading: Bool, inspecting: Bool, hidden: Bool, x: CGFloat, clip: CGFloat)?

    init(content: Root, reveal: Bool) {
      root = NSHostingView(rootView: content)
      maskLayer = reveal ? CALayer() : nil
      super.init(frame: .zero)
      wantsLayer = true
      root.sizingOptions = [.intrinsicContentSize]
      root.safeAreaRegions = []
      root.autoresizingMask = [.width, .height]
      addSubview(root)
      if let maskLayer {
        maskLayer.backgroundColor = NSColor.black.cgColor
        maskLayer.anchorPoint = .zero
        layer?.mask = maskLayer
      }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
      super.layout()
      if let maskLayer {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskLayer.bounds.size = bounds.size
        CATransaction.commit()
      }
    }

    func update(
      reading: Bool, inspecting: Bool, destination: CGFloat,
      revealFrom: CGFloat?,
      reduceMotion: Bool, sidebarHidden: Bool = false, fadesSidebar: Bool = false,
      initial: CGFloat? = nil
    ) {
      let clip = revealFrom ?? 0
      let previous = last
      last = (reading, inspecting, sidebarHidden, destination, clip)
      let toggling = previous.map { $0.hidden != sidebarHidden } ?? false
      let motion: Motion = toggling ? .sidebar : .pane
      let switching = previous?.reading != reading || previous?.inspecting != inspecting
      guard
        switching || toggling || previous?.x != destination || previous?.clip != clip || reduceMotion
      else { return }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      maskLayer?.position.x = clip
      // A geometry-only update moves the model immediately. It must not
      // cancel the remaining additive displacement on just one of the panes.
      guard switching || toggling || reduceMotion else { return }
      if let maskLayer {
        motion.slide(
          maskLayer, from: previous?.clip ?? clip, to: clip, on: window?.screen,
          animated: (switching || toggling) && !reduceMotion)
      }
      if let layer {
        if fadesSidebar {
          Motion.sidebar.fade(
            layer, from: (previous?.hidden ?? sidebarHidden) ? 0 : 1, to: sidebarHidden ? 0 : 1,
            on: window?.screen, animated: toggling && !reduceMotion)
        }
        // The first view update can precede attachment to the window.
        let start = previous?.x ?? initial ?? destination
        let screen = window?.screen ?? (start == destination ? nil : NSScreen.main)
        motion.slide(
          layer, from: start, to: destination, on: screen,
          animated: (switching || toggling) && !reduceMotion)
      }
    }
  }
}

extension EnvironmentValues {
  @Entry var listHeadingInset: CGFloat = ControlMetrics.inset
  @Entry var sidebarInset: CGFloat = 0
  @Entry var expandedSidebarWidth: CGFloat = 0
  @Entry var textColumnWidth: CGFloat?
  @Entry var readingColumn = false
  @Entry var columnWidth: CGFloat = 0
}

/// Compensate for the column changing width while its leading edge is moving.
/// In particular, a trailing button in the last column stays fixed in the window.
struct ColumnTools<Content: View>: View {
  enum Anchor { case center, trailing, afterTabs }
  let anchor: Anchor
  @ViewBuilder let content: Content
  @Environment(\.readingColumn) private var reading
  @Environment(\.columnWidth) private var width
  @Environment(\.listHeadingInset) private var leading

  private var position: CGFloat {
    switch anchor {
    case .center: width / 2
    case .trailing: width
    case .afterTabs: leading
    }
  }

  var body: some View {
    PaneMotion(reading: reading, destination: position) {
      HStack(spacing: ControlMetrics.spacing) { content }.glassGroup()
    }
    .fixedSize()
  }
}
