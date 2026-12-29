import SwiftUI

/// Paired layers (a pane and its mask, or a toolbar and its column) need
/// identical, bounded timing in both SwiftUI and Core Animation.
enum Motion: CaseIterable {
  case feedback, selection, sidebar, pane

  var duration: TimeInterval {
    switch self {
    case .feedback: 0.115
    case .selection: 0.215
    case .sidebar: 0.26
    case .pane: 0.315
    }
  }

  // Keep the peak step bounded even when a 60 Hz display misses a refresh.
  private var curve: (x1: Double, y1: Double, x2: Double, y2: Double) {
    switch self {
    case .selection: (0.27, 0.06, 0.39, 1)
    // Peak early and leave time to brake. A two-frame gap stays below
    // 24% of the travel. Both curves start at rest for additive reversals.
    case .sidebar: (0.24, 0, 0.41, 1)
    case .pane: (0.34, 0, 0.43, 1)
    case .feedback: (0.28, 0.20, 0.32, 1)
    }
  }

  func animation(reduced: Bool) -> Animation? {
    guard !reduced else { return nil }
    let c = curve
    return .timingCurve(c.x1, c.y1, c.x2, c.y2, duration: duration)
  }

  /// Map one portion of a shared timeline to a smooth, reversible fade.
  static func progress(_ visibility: Double, from start: Double, to end: Double) -> Double {
    let x = min(1, max(0, (visibility - start) / (end - start)))
    return x * x * (3 - 2 * x)
  }

  /// Local interactions can carry velocity through a change of target.
  /// Reserve the slight rebound for small controls, away from reading text.
  enum Response: CaseIterable {
    case press, release, disclosure

    func animation(reduced: Bool) -> Animation? {
      guard !reduced else { return nil }
      switch self {
      case .press: return .smooth(duration: 0.12)
      case .release: return .spring(duration: 0.26, bounce: 0.16)
      case .disclosure: return .smooth(duration: Motion.disclosure.response)
      }
    }
  }
}

extension View {
  /// Animate only the rendered button. Its slot, hit area and neighbors stay put.
  func pressResponse(_ pressed: Bool, scale: CGFloat) -> some View {
    modifier(PressResponse(pressed: pressed, scale: scale))
  }
}

private struct PressResponse: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduced
  let pressed: Bool
  let scale: CGFloat

  func body(content: Content) -> some View {
    let response: Motion.Response = pressed ? .press : .release
    content.animation(response.animation(reduced: reduced)) {
      $0.scaleEffect(pressed && !reduced ? scale : 1)
    }
  }
}

extension Motion {
  /// Each request contributes just the change in destination. Core Animation
  /// keeps evaluating earlier contributions until they decay to zero, including
  /// during the layout work between a second click and the next display commit.
  @MainActor func slide(
    _ layer: CALayer, from previous: CGFloat, to destination: CGFloat,
    on screen: NSScreen?, animated: Bool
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
    let start =
      old == nil
      ? Float(previous)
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

  @MainActor func configure(_ animation: CAAnimation, on screen: NSScreen, interrupted: Bool) {
    let c = curve
    animation.duration = duration
    animation.timingFunction = CAMediaTimingFunction(
      controlPoints: Float(c.x1), interrupted ? 0 : Float(c.y1), Float(c.x2), Float(c.y2))
    Self.matchDisplay(animation, on: screen)
  }

  @MainActor static func matchDisplay(_ animation: CAAnimation, on screen: NSScreen) {
    let rate = Float(screen.maximumFramesPerSecond)
    if rate > 0 {
      animation.preferredFrameRateRange = CAFrameRateRange(
        minimum: rate, maximum: rate, preferred: rate)
    }
  }

  @MainActor func liftEdge(_ layer: CALayer, on screen: NSScreen?, animated: Bool) {
    let key = "bench.edge"
    guard animated, let screen else {
      layer.removeAnimation(forKey: key)
      return
    }
    let shadow = CAKeyframeAnimation(keyPath: "shadowOpacity")
    shadow.values = [layer.presentation()?.shadowOpacity ?? 0, 0.15, 0.10, 0]
    shadow.keyTimes = [0, 0.24, 0.72, 1]
    shadow.fillMode = .backwards
    configure(shadow, on: screen, interrupted: layer.animation(forKey: key) != nil)
    layer.add(shadow, forKey: key)
  }
}

extension Motion {
  static func track(_ key: String, _ values: [Any]) -> CAKeyframeAnimation {
    let track = CAKeyframeAnimation(keyPath: key)
    track.values = values
    return track
  }

  static let disclosure = SpringCurve(duration: 0.24)

  /// Use the same response as SwiftUI, including the settling tail. Sample
  /// once per curve, then let the compositor interpolate at its own cadence.
  struct SpringCurve: Sendable {
    let response: Double
    let duration: Double
    let samples: [Double]

    init(duration response: Double) {
      self.response = response
      let spring = Spring.smooth(duration: response)
      let duration = spring.settlingDuration
      self.duration = duration
      let count = Int(ceil(120 * duration))
      samples =
        (0..<count).map {
          spring.value(target: 1.0, time: duration * Double($0) / Double(count))
        } + [1]
    }

    @MainActor func group(_ tracks: [CAAnimation], on screen: NSScreen) -> CAAnimationGroup {
      let group = CAAnimationGroup()
      group.duration = duration
      group.fillMode = .backwards
      Motion.matchDisplay(group, on: screen)
      for track in tracks { track.duration = duration }
      group.animations = tracks
      return group
    }
  }
}
