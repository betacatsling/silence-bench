import AppKit
import SwiftUI

/// SwiftUI lays out both panes at their final sizes. Core Animation interpolates
/// only a clip or a translation, without calling SwiftUI on each display refresh.
struct PaneMotion<Content: View>: NSViewRepresentable {
  enum Effect { case reveal, translate }
  let effect: Effect
  let reading: Bool
  let destination: CGFloat
  @ViewBuilder var content: Content

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  func makeNSView(context: Context) -> Host {
    Host(content: Root(content: content, values: context.environment), effect: effect)
  }

  func updateNSView(_ host: Host, context: Context) {
    host.root.rootView = Root(content: content, values: context.environment)
    host.update(
      reading: reading, destination: destination,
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
    private var last: (reading: Bool, destination: CGFloat)?

    init(content: Root, effect: Effect) {
      root = NSHostingView(rootView: content)
      maskLayer = effect == .reveal ? CALayer() : nil
      super.init(frame: .zero)
      wantsLayer = true
      root.sizingOptions = []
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

    func update(reading: Bool, destination: CGFloat, reduceMotion: Bool) {
      guard let moving = maskLayer ?? layer else { return }
      let previous = last
      last = (reading, destination)
      let changedMode = previous?.reading != reading
      guard changedMode || previous?.destination != destination || reduceMotion else { return }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      maskLayer?.position.x = destination
      Motion.pane.slide(
        moving, from: previous?.destination ?? destination, to: destination,
        on: window?.screen, animated: changedMode && !reduceMotion)
      CATransaction.commit()
    }
  }
}
