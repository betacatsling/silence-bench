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
    // Reveal most of the column in the first half, then settle without bouncing.
    case .sidebar: (0.22, 0, 0.12, 1)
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
    let timing = Animation.timingCurve(c.x1, c.y1, c.x2, c.y2, duration: duration)
    return self == .sidebar ? Animation(SidebarAnimation(timing: timing)) : timing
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
    group.duration = duration
    let c = curve
    // An interrupted slide is still contributing velocity. Start the
    // additional displacement at rest to avoid a one-frame counterstep.
    let inFlight = layer.animationKeys()?.contains { $0.hasPrefix(prefix) } == true
    group.timingFunction = CAMediaTimingFunction(
      controlPoints: Float(c.x1), inFlight ? 0 : Float(c.y1), Float(c.x2), Float(c.y2))
    let rate = Float(screen.maximumFramesPerSecond)
    if rate > 0 {
      group.preferredFrameRateRange = CAFrameRateRange(
        minimum: rate, maximum: rate, preferred: rate)
    }
    layer.add(group, forKey: prefix + UUID().uuidString)
  }
}

/// A focused field can delay layout while AppKit updates its field editor.
/// Keep the reveal continuous even if the next sample is already at the end
/// of the timing curve. Each reversal has its own SwiftUI animation state.
private struct SidebarAnimation: CustomAnimation {
  let timing: Animation

  private enum Progress: AnimationStateKey {
    static let defaultValue = 0.0
  }

  func animate<V: VectorArithmetic>(
    value: V, time: TimeInterval, context: inout AnimationContext<V>
  ) -> V? {
    let target = timing.animate(value: value, time: time, context: &context)
    let distance = value.magnitudeSquared
    guard distance > 0 else { return nil }
    let fraction = target.map { sqrt($0.magnitudeSquared / distance) } ?? 1
    // On a 60 Hz display two layout updates can land in one refresh during
    // a reversal. Keep their combined travel below a quarter of the column.
    let next = min(fraction, context.state[Progress.self] + 0.115)
    context.state[Progress.self] = next
    guard next < 1 else { return nil }
    return value.scaled(by: next)
  }
}
