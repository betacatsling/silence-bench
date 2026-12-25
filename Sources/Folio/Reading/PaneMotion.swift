import AppKit
import SwiftUI

/// SwiftUI lays out both panes at their final sizes. Core Animation interpolates
/// only a clip or a translation, without calling SwiftUI on each display refresh.
struct PaneMotion<Content: View>: NSViewRepresentable {
  let reading: Bool
  var inspecting = false
  let sidebarHidden: Bool
  let destination: CGFloat
  var revealFrom: CGFloat? = nil
  @ViewBuilder var content: Content

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
    if proposal.width == nil { return nsView.root.fittingSize }
    return proposal.replacingUnspecifiedDimensions()
  }

  // The window can apply its preferred scheme after the first layout.
  // Observe it explicitly so a stationary pane does not keep the launch
  // appearance until the next sidebar toggle or window resize.
  @Environment(\.colorScheme) private var colorScheme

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
      reading: reading, inspecting: inspecting, sidebarHidden: sidebarHidden,
      destination: destination,
      revealFrom: revealFrom,
      reduceMotion: context.environment.accessibilityReduceMotion)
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
      reading: Bool, inspecting: Bool, sidebarHidden: Bool, destination: CGFloat,
      revealFrom: CGFloat?,
      reduceMotion: Bool
    ) {
      let clip = revealFrom ?? 0
      let previous = last
      last = (reading, inspecting, sidebarHidden, destination, clip)
      let switching = previous?.reading != reading || previous?.inspecting != inspecting
      let sliding = previous?.hidden != sidebarHidden
      guard
        switching || sliding || previous?.x != destination || previous?.clip != clip || reduceMotion
      else { return }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      if let maskLayer {
        maskLayer.position.x = clip
        Motion.pane.slide(
          maskLayer, from: previous?.clip ?? clip, to: clip, on: window?.screen,
          animated: (switching || sliding) && !reduceMotion)
      }
      if let layer {
        Motion.pane.slide(
          layer, from: previous?.x ?? destination, to: destination, on: window?.screen,
          animated: (switching || sliding) && !reduceMotion)
      }
      CATransaction.commit()
    }
  }
}

extension EnvironmentValues {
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
  @Environment(\.sidebarInset) private var inset

  private var position: CGFloat {
    switch anchor {
    case .center: width / 2
    case .trailing: width
    case .afterTabs: ReadingTabs.leadingInset(sidebarHidden: inset == 0)
    }
  }

  var body: some View {
    PaneMotion(reading: reading, sidebarHidden: inset == 0, destination: position) {
      HStack(spacing: ControlMetrics.spacing) { content }.glassGroup()
    }
    .fixedSize()
  }
}
