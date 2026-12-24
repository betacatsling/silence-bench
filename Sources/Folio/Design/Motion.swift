import SwiftUI

/// Use the same short, non-overshooting curve for a given distance throughout the app.
/// Only the moving property gets an animation. Text, selection and hit areas change immediately.
enum Motion {
  case feedback, selection, pane

  var duration: TimeInterval {
    switch self {
    case .feedback: 0.115
    case .selection: 0.17
    case .pane: 0.225
    }
  }

  func animation(reduced: Bool) -> Animation? {
    guard !reduced else { return nil }
    return .timingCurve(0.28, 0.20, 0.32, 1, duration: duration)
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
    group.duration = duration
    group.timingFunction = CAMediaTimingFunction(controlPoints: 0.28, 0.20, 0.32, 1)
    let rate = Float(screen.maximumFramesPerSecond)
    if rate > 0 {
      group.preferredFrameRateRange = CAFrameRateRange(
        minimum: rate, maximum: rate, preferred: rate)
    }
    layer.add(group, forKey: prefix + UUID().uuidString)
  }
}
