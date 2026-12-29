import SwiftUI

/// The field joins the responder chain at full size. Only the capsule's
/// leading edge and the contents move. Keep the editor through the exit
/// so its last letters can follow the magnifier back into the button.
struct SearchReveal: NSViewRepresentable {
  let control: SearchControl?
  @Environment(\.colorScheme) private var scheme

  func makeNSView(context: Context) -> Host { Host() }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  func updateNSView(_ host: Host, context: Context) {
    var values = context.environment
    values.colorScheme = scheme
    host.show(
      control.map { Root(content: $0, values: values) }, reduced: values.accessibilityReduceMotion)
  }

  typealias Root = PaneMotion<SearchControl>.Root

  final class Host: NSView {
    private let capsule = NSView()
    private let key = "bench.search"
    private var field: NSHostingView<Root>?
    private var open = false
    private var generation = 0

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      capsule.wantsLayer = true
      clipsToBounds = false
      capsule.clipsToBounds = false
      capsule.autoresizingMask = [.width, .height]
      capsule.layer?.cornerRadius = ControlMetrics.height / 2
      capsule.layer?.cornerCurve = .continuous
      addSubview(capsule)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { open ? super.hitTest(point) : nil }

    override func setFrameSize(_ size: NSSize) {
      if size != frame.size, capsule.layer?.animation(forKey: key) != nil { settle() }
      super.setFrameSize(size)
    }

    func show(_ next: Root?, reduced: Bool) {
      if let next {
        if let field {
          field.rootView = next
        } else {
          let field = NSHostingView(rootView: next)
          field.sizingOptions = []
          field.safeAreaRegions = []
          field.frame = bounds
          field.autoresizingMask = [.width, .height]
          capsule.addSubview(field)
          self.field = field
        }
      }
      guard open != (next != nil) || (reduced && capsule.layer?.animation(forKey: key) != nil)
      else { return }
      open = next != nil
      let travel = bounds.width - ControlMetrics.height
      guard let screen = window?.screen, let clip = capsule.layer, !reduced, travel > 0 else {
        settle()
        return
      }
      let old = clip.animation(forKey: key) == nil ? nil : clip.presentation()?.bounds.width
      let from = old.map { min(1, max(0, ($0 - ControlMetrics.height) / travel)) } ?? (open ? 0 : 1)
      let to: CGFloat = open ? 1 : 0
      let progress = Motion.disclosure.samples.map { from + (to - from) * $0 }
      generation += 1
      let request = generation
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      CATransaction.setCompletionBlock { [weak self] in
        Task { @MainActor in
          guard let self, self.generation == request else { return }
          self.settle()
        }
      }
      defer { CATransaction.commit() }
      // During a sidebar slide the inner editor has its own, synchronized
      // position. Clip only for the actual magnifier-to-field transition.
      clip.masksToBounds = true
      let offsets = progress.map { (1 - $0) * travel }
      // The toggle stays in the same trailing slot as in the reader.
      // Start the capsule one tool slot to its left, over the magnifier.
      let grow = travel - ControlMetrics.height - 2
      let positions = progress.map {
        let dx = (grow - travel * clip.anchorPoint.x) * (1 - $0)
        return NSValue(point: CGPoint(x: clip.position.x + dx, y: clip.position.y))
      }
      let sizes = offsets.map {
        NSValue(size: CGSize(width: bounds.width - $0, height: bounds.height))
      }
      let group = Motion.disclosure.group(
        [
          Motion.track("position", positions),
          Motion.track("bounds.size", sizes),
          Motion.track("opacity", progress.map { min(1, 3 * $0) }),
        ], on: screen)
      group.fillMode = .both
      group.isRemovedOnCompletion = false
      clip.add(group, forKey: key)
    }

    private func settle() {
      generation += 1
      capsule.layer?.removeAnimation(forKey: key)
      capsule.layer?.masksToBounds = false
      if !open {
        field?.removeFromSuperview()
        field = nil
      }
    }
  }
}
