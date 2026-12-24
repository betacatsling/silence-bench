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
  /// A reversal begins at the displayed position, even if the model has already
  /// reached its previous destination. Layout changes and direct drags snap.
  func translation(from previous: CGFloat, residual: CGFloat, to destination: CGFloat) -> CGFloat {
    previous + residual - destination
  }

  @MainActor func slide(
    _ layer: CALayer, from previous: CGFloat, to destination: CGFloat,
    on screen: NSScreen?, animated: Bool, stretch: Bool = false
  ) {
    let key = "bench.slide"
    let current = layer.presentation()?.transform ?? CATransform3DIdentity
    let delta = translation(from: previous, residual: current.m41, to: destination)
    layer.removeAnimation(forKey: key)
    guard animated, abs(delta) > 0.5, let screen else { return }

    let slide = CABasicAnimation(keyPath: "transform.translation.x")
    slide.isAdditive = true
    slide.fromValue = delta
    slide.toValue = 0
    slide.duration = duration
    let group = CAAnimationGroup()
    group.animations = [slide]
    if stretch {
      let lens = CAKeyframeAnimation(keyPath: "transform.scale.x")
      lens.values = [current.m11, 1.12, 1]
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
    layer.add(group, forKey: key)
  }
}
