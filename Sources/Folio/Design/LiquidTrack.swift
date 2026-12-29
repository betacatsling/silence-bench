import SwiftUI

/// Position is measured in segments, not points. The leading edge pulls ahead
/// halfway between two buttons. Both edges settle inside the group's capsule.
struct LiquidTrack {
  let count: Int
  let width: CGFloat
  let inset: CGFloat

  var stride: CGFloat { max(0, width - 2 * inset) / CGFloat(max(1, count)) }

  func position(at x: CGFloat) -> CGFloat {
    guard stride > 0 else { return 0 }
    return min(CGFloat(max(0, count - 1)), max(0, (x - inset) / stride - 0.5))
  }

  func bounds(at position: CGFloat) -> ClosedRange<CGFloat> {
    let index = min(CGFloat(max(0, count - 1)), max(0, position))
    let left = inset + index * stride
    let extensionWidth = stride * 0.12 * pow(sin(.pi * index), 2)
    return max(
      inset, left - extensionWidth)...min(max(inset, width - inset), left + stride + extensionWidth)
  }
}

/// The labels and hit regions stay fixed. Only a small, non-interactive
/// highlight layer moves, at the same refresh rate as the reader panels.
struct LiquidHighlight: NSViewRepresentable {
  let track: LiquidTrack
  let position: CGFloat
  var selected = false
  var dragging = false
  var visible = true

  func makeNSView(context: Context) -> Surface { Surface() }
  func updateNSView(_ view: Surface, context: Context) {
    let env = context.environment
    let dark = env.colorScheme == .dark
    let plain = env.benchGlass.level == 0
    let contrast = env.colorSchemeContrast == .increased
    let tint = selected ? env.benchAccent : Color.primary
    let fill = tint.opacity(selected ? (dark ? 0.23 : 0.16) : 0.10)
    let rim = contrast ? tint : Color.white.opacity(plain ? 0 : dark ? 0.2 : 0.65)
    let edges = track.bounds(at: position)
    let center = (edges.lowerBound + edges.upperBound) / 2
    let lens = view.lens
    let motion = selected ? Motion.selection : .feedback
    let moved = view.center != center || view.width != track.width
    let reduced = env.accessibilityReduceMotion
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    lens.backgroundColor = fill.resolve(in: env).cgColor
    lens.borderColor = rim.resolve(in: env).cgColor
    lens.borderWidth = contrast ? 1 : 0.8
    lens.colors =
      plain
      ? nil
      : [
        CGColor(gray: 1, alpha: dark ? 0.13 : 0.49),
        CGColor(gray: 1, alpha: 0), CGColor(gray: 1, alpha: 0.1),
      ]
    let height = ControlMetrics.height - 6
    let width = edges.upperBound - edges.lowerBound
    let previousWidth = lens.presentation()?.bounds.width ?? lens.bounds.width
    lens.bounds.size = CGSize(width: width, height: height)
    lens.cornerRadius = height / 2
    lens.position = CGPoint(x: center, y: height / 2)
    if view.visible != visible || reduced {
      Motion.feedback.fade(
        lens, from: view.visible == true ? 1 : 0, to: visible ? 1 : 0,
        on: view.window?.screen, animated: view.visible != nil && !reduced)
    }
    if moved || reduced || dragging || view.wasDragging || view.visible != visible {
      let animate = !dragging && !reduced && view.width == track.width && view.visible == true
        && visible
      let start = view.center ?? center
      motion.slide(
        lens, from: start, to: center, on: view.window?.screen, animated: animate)
      view.reshape(
        from: previousWidth, travel: abs(center - start), motion: motion, animated: animate)
    }
    view.width = track.width
    view.center = center
    view.wasDragging = dragging
    view.visible = visible
    CATransaction.commit()
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: Surface, context: Context) -> CGSize? {
    CGSize(width: track.width, height: ControlMetrics.height - 6)
  }

  final class Surface: NSView {
    let lens = CAGradientLayer()
    var width: CGFloat?
    var center: CGFloat?
    var wasDragging = false
    var visible: Bool?

    // Displacements can add, widths cannot. Replace only the width animation
    // on reversal. Animate bounds so the rounded end caps stay circular.
    func reshape(from start: CGFloat, travel: CGFloat, motion: Motion, animated: Bool) {
      let key = "bench.lens.width"
      let end = lens.bounds.width
      guard animated, let screen = window?.screen, start > 0, end > 0 else {
        lens.removeAnimation(forKey: key)
        return
      }
      let width = CAKeyframeAnimation(keyPath: "bounds.size.width")
      if wasDragging {
        // The pointer already stretched the highlight. Release from that width.
        width.values = [start, end]
      } else {
        let crest = end + min(travel, end) * 0.18
        width.values = [start, max(start, crest), end]
        width.keyTimes = [0, 0.44, 1]
      }
      width.fillMode = .backwards
      motion.configure(width, on: screen, interrupted: lens.animation(forKey: key) != nil)
      lens.add(width, forKey: key)
    }
    override init(frame frameRect: NSRect) {
      super.init(frame: frameRect)
      wantsLayer = true
      layer?.addSublayer(lens)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}
