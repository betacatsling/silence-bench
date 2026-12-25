import SwiftUI

/// Use the same short, non-overshooting curve for a given distance throughout the app.
/// Only the moving property gets an animation. Text, selection and hit areas change immediately.
enum Motion {
  case feedback, selection, sidebar, pane

  var duration: TimeInterval {
    switch self {
    case .feedback: 0.115
    case .selection: 0.17
    case .sidebar: 0.20
    case .pane: 0.225
    }
  }

  // Keep the peak step bounded even when a 60 Hz display misses a refresh.
  private var curve: (x1: Double, y1: Double, x2: Double, y2: Double) {
    switch self {
    case .selection: (1.0 / 3, 0.16, 2.0 / 3, 1)
    // Distribute the reveal over the same 200 ms. Even if one 60 Hz
    // refresh is missed, the divider travels less than 24% of its path.
    case .sidebar: (0.16, 0, 0.60, 1)
    // A pane and its counter-moving toolbar must use exactly the same
    // easing, even if only one still has a prior animation attached.
    // Limit the initial contribution of a new slide to under 4.5 points
    // at 60 Hz, even when reversing the full 465-point inspector.
    case .pane: (0.46, 0, 0.70, 1)
    case .feedback: (0.28, 0.20, 0.32, 1)
    }
  }

  func animation(reduced: Bool) -> Animation? {
    guard !reduced else { return nil }
    let c = curve
    return .timingCurve(c.x1, c.y1, c.x2, c.y2, duration: duration)
  }
}

extension Motion {
  /// Each request contributes just the change in destination. Core Animation
  /// keeps evaluating earlier contributions until they decay to zero, including
  /// during the layout work between a second click and the next display commit.
  @MainActor func slide(
    _ layer: CALayer, from previous: CGFloat, to destination: CGFloat,
    on screen: NSScreen?, animated: Bool, stretch: Bool = false
  ) {
    let prefix = "bench.slide."
    guard animated, let screen else {
      for key in layer.animationKeys() ?? [] where key.hasPrefix(prefix) {
        layer.removeAnimation(forKey: key)
      }
      return
    }
    let delta = previous - destination
    guard delta != 0 else { return }
    let slide = CABasicAnimation(keyPath: "transform.translation.x")
    slide.isAdditive = true
    slide.fromValue = delta
    slide.toValue = 0
    slide.duration = duration
    let group = CAAnimationGroup()
    group.animations = [slide]
    if stretch {
      let lens = CAKeyframeAnimation(keyPath: "transform.scale.x")
      lens.values = [layer.presentation()?.transform.m11 ?? 1, 1.12, 1]
      lens.duration = duration
      group.animations?.append(lens)
    }
    // The model layer already has the final position. Hold the additive
    // starting offset until the compositor starts the first animation frame.
    group.fillMode = .backwards
    // An interrupted slide is still contributing velocity. Start the
    // additional displacement at rest to avoid a one-frame counterstep.
    let inFlight = layer.animationKeys()?.contains { $0.hasPrefix(prefix) } == true
    configure(group, on: screen, interrupted: inFlight)
    layer.add(group, forKey: prefix + UUID().uuidString)
  }

  /// Opacity is bounded. Adding two overlapping fades can clamp one of the
  /// intermediate values to zero and flash the sidebar off during reversal.
  /// Replace the fade from the value actually on screen, keeping slides intact.
  @MainActor func fade(
    _ layer: CALayer, from previous: CGFloat, to destination: CGFloat,
    on screen: NSScreen?, animated: Bool
  ) {
    let key = "bench.fade.opacity"
    let old = layer.animation(forKey: key) as? CABasicAnimation
    let start = old == nil ? Float(previous)
      : layer.presentation()?.opacity ?? (old?.fromValue as? Float) ?? Float(previous)
    let end = Float(destination)
    layer.opacity = end
    guard animated, let screen, start != end else {
      layer.removeAnimation(forKey: key)
      return
    }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = start
    fade.toValue = end
    fade.fillMode = .backwards
    configure(fade, on: screen, interrupted: old != nil)
    layer.add(fade, forKey: key)
  }

  @MainActor private func configure(_ animation: CAAnimation, on screen: NSScreen, interrupted: Bool) {
    let c = curve
    animation.duration = duration
    animation.timingFunction = CAMediaTimingFunction(
      controlPoints: Float(c.x1), interrupted ? 0 : Float(c.y1), Float(c.x2), Float(c.y2))
    let rate = Float(screen.maximumFramesPerSecond)
    if rate > 0 {
      animation.preferredFrameRateRange = CAFrameRateRange(
        minimum: rate, maximum: rate, preferred: rate)
    }
  }
}
